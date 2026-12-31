require "test_helper"

class Nibble::Cp::OrderableTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper

  setup do
    sign_in_as users(:editor)
    path = @nibble_themes.join("site_schema/collections/team.yml")
    path.dirname.mkpath
    path.write({ "schema" => 1, "title" => "Team", "blueprints" => [ "member" ], "orderable" => true }.to_yaml)
    blueprint = @nibble_themes.join("site_schema/blueprints/collections/team/member.yml")
    blueprint.dirname.mkpath
    blueprint.write({ "schema" => 1, "title" => "Member", "tabs" => { "main" => { "sections" => [ { "fields" => [ { "handle" => "title", "field" => { "type" => "text" } } ] } ] } } }.to_yaml)
    Nibble.reset_schema!
    users(:editor).roles.first.update!(abilities: users(:editor).roles.first.abilities + %w[entries.team.*])
  end

  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["props"]
  def member(title) = publish_entry(create_entry("team", { "title" => title })).reload
  def on_site = Nibble::Query.build({ from: "entries:team" }, Nibble::Query::Context.public).result.records.map(&:title)
  def reorder(*members) = post("/cp/collections/team/entries/reorder", params: { order: members.map { |one| { id: one.id } } })

  test "the site and the list follow the order people chose, and a new entry goes last" do
    ada, bob, cy = %w[Ada Bob Cy].map { |name| member(name) }
    reorder(cy, ada, bob)
    assert_equal %w[Cy Ada Bob], on_site

    member("Abe")
    assert_equal %w[Cy Ada Bob Abe], on_site
    get "/cp/collections/team"
    assert_equal %w[Cy Ada Bob Abe], props["listing"]["rows"].pluck("title")
    get "/cp/collections/team?view=order"
    assert_equal %w[Cy Ada Bob Abe], props["tree"].pluck("title")
  end

  test "entries from before a collection was orderable are listed by title until someone moves one" do
    %w[Cy Ada Bob].each { |name| member(name) }
    Nibble::Records::Entry.where(collection: "team").update_all(position: nil)

    assert_equal %w[Ada Bob Cy], on_site
  end

  test "several can go to the top or the bottom together, keeping their order" do
    ada, bob, cy, dee = %w[Ada Bob Cy Dee].map { |name| member(name) }
    act = ->(handle, *members) { post "/cp/actions", params: { resource: "collections.team", handle:, ids: members.map(&:id) } }

    act.("move_top", dee, cy)
    assert_equal %w[Cy Dee Ada Bob], on_site
    act.("move_bottom", cy, ada)
    assert_equal %w[Dee Bob Cy Ada], on_site
  end

  test "publishing a draft made before a reorder keeps the new place" do
    ada, bob = member("Ada"), member("Bob")
    lifecycle(ada, :save, "title" => "Ada L")
    reorder(bob, ada)
    lifecycle(ada.reload, :publish)

    assert_equal [ "Bob", "Ada L" ], on_site
  end

  test "someone who can only edit their own entries can't move everyone else's" do
    ada = member("Ada")
    users(:editor).roles.each { |role| role.update!(abilities: %w[entries.team.view entries.team.edit_own]) }

    get "/cp/collections/team?view=order"
    assert_equal [ "list" ], props["collection"]["views"]
    assert_not_includes props["listing"]["actions"].pluck("handle"), "move_top"
    post "/cp/actions", params: { resource: "collections.team", handle: "move_top", ids: [ ada.id ] }
    assert_response :forbidden
  end

  test "a collection that isn't orderable can't be reordered" do
    first = create_entry("articles", { "title" => "First" })
    post "/cp/collections/articles/entries/reorder", params: { order: [ { id: create_entry("articles", { "title" => "Second" }).id }, { id: first.id } ] }

    assert_nil first.reload.position
  end
end
