require "test_helper"

class Nibble::Cp::BulkEditFieldTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper

  setup { sign_in_as users(:editor) }

  def article(title, values = {}) = publish_entry(create_entry("articles", { "title" => title, **values })).reload
  def change(field, value, *records, resource: "collections.articles") = post("/cp/actions", params: { resource:, handle: "edit_field", ids: records.map(&:id), values: { field:, value: } }, as: :json)

  test "only fields that make sense to share are offered, whatever they depend on" do
    get "/cp/actions/fields", params: { resource: "collections.articles" }
    offered = response.parsed_body["fields"].pluck("handle")

    assert_includes offered, "related"
    assert_empty offered & %w[title body blocks], "each page has its own"
    assert_equal offered.sort, response.parsed_body["meta"].keys.sort
  end

  test "live entries change on the site at once, and a draft in progress stays one with the change in it" do
    target, first, second = article("Target"), article("First"), article("Second")
    lifecycle(second, :save, "title" => "Second, unfinished")
    change("related", [ target.id.to_s ], first, second)

    assert_equal [ target.id.to_s ], first.reload.data["related"].map(&:to_s)
    assert_equal "Second", second.reload.title, "the unfinished title must not go live with it"
    assert_equal [ target.id.to_s ], second.data["related"].map(&:to_s)
    assert_equal [ "Second, unfinished", [ target.id.to_s ] ], [ second.draft.data["title"], second.draft.data["related"].map(&:to_s) ]
    assert_match "2 items updated", flash[:notice]
  end

  test "without the right to publish, a live entry keeps the change as a draft" do
    target, first = article("Target"), article("First")
    users(:editor).roles.each { |role| role.update!(abilities: %w[entries.articles.view entries.articles.edit]) }
    change("related", [ target.id.to_s ], first)

    assert_empty first.reload.data["related"].to_a
    assert_equal [ target.id.to_s ], first.draft.data["related"].map(&:to_s)
    assert_match "draft", flash[:notice]
  end

  test "a field that isn't offered is refused" do
    first = article("First", "blocks" => [ { "type" => "quote" } ])
    change("title", "Same", first)
    assert_response :bad_request
    change("blocks", [], first)
    assert_response :bad_request
    assert_equal [ "First", 1 ], [ first.reload.title, first.data["blocks"].size ]
  end

  test "a value the field refuses changes nothing, and says which entry and why" do
    first = article("First", "seats" => 10)
    change("seats", 3, first)

    assert_equal 10, first.reload.data["seats"]
    assert_match(/First: .*10/, flash[:alert])
  end

  test "terms can be changed together too" do
    @nibble_themes.join("records/schema/blueprints/taxonomies/tags/tag.yml").write({ "title" => "Tag", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "title", "field" => { "type" => "text" } }, { "handle" => "colour", "field" => { "type" => "text" } }
    ] } ] } } }.to_yaml)
    Nibble.reset_schema!
    tags = %w[News Events].map { |title| lifecycle(Nibble::Records::Term.new(taxonomy: "tags"), :create, "title" => title).record }
    change("colour", "red", *tags, resource: "taxonomies.tags")

    assert_equal %w[red red], tags.map { |tag| tag.reload.data["colour"] }
  end
end
