require "test_helper"

class Nibble::Cp::TakedownTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper

  setup { sign_in_as users(:editor) }

  def article(title, values = {}) = publish_entry(create_entry("articles", { "title" => title, **values })).reload
  def usage(*records) = get("/cp/actions/usage", params: { resource: "collections.articles", ids: records.map(&:id) }).then { response.parsed_body }
  def act(handle, *records, **values) = post("/cp/actions", params: { resource: "collections.articles", handle:, ids: records.map(&:id), values: })

  test "before several are taken down, the ones other pages use are named with what uses them" do
    used, unused = article("Used"), article("Unused")
    article("Home", "related" => [ used.id.to_s ])

    assert_equal({ "used" => [ { "title" => "Used", "total" => 1, "by" => [ "Home" ] } ], "total" => 1, "addresses" => true }, usage(used, unused))
    assert_equal({ "used" => [], "total" => 0, "addresses" => false }, usage(create_entry("articles", { "title" => "Draft" })))
  end

  test "what uses a page is counted but not named to someone who can't see it" do
    used = article("Used")
    guide = create_entry("docs", { "title" => "Private", "body" => "Text" })
    Nibble::Records::Relation.create!(source: guide, target_type: "entry", target_id: used.id, field: "related", locale: "en")
    users(:editor).roles.each { |role| role.update!(abilities: %w[entries.articles.*]) }

    assert_equal [ { "title" => "Used", "total" => 1, "by" => [] } ], usage(used)["used"]
  end

  test "visitors to pages taken down are sent where the person said, until the page is back" do
    first, second = article("First"), article("Second")
    act("unpublish", first, second, redirect_to: "/articles")
    assert_equal [ [ first.uri, "/articles", 302 ], [ second.uri, "/articles", 302 ] ], Nibble::Records::Redirect.order(:id).pluck(:from, :to, :status)

    lifecycle(first.reload, :publish)
    assert_equal [ second.uri ], Nibble::Records::Redirect.pluck(:from), "a page answers at its own address again"
  end

  test "a redirect someone made by hand stays when a page is published at its address" do
    entry = article("First")
    lifecycle(entry, :unpublish)
    Nibble::Records::Redirect.create!(from: entry.uri, to: "/elsewhere")

    lifecycle(entry.reload, :publish)
    assert Nibble::Records::Redirect.exists?(from: entry.uri)
  end

  test "an address off the site, or the page's own, is refused and the page stays up" do
    entry = article("First")
    [ "https://evil.test/", "//evil.test", "elsewhere", entry.uri ].each do |to|
      post "/cp/collections/articles/entries/#{entry.id}/unpublish", params: { entry: { redirect_to: to } }
      assert entry.reload.live?, to
    end
    assert_empty Nibble::Records::Redirect.all
  end

  test "a page moved to the trash from its editor can leave a redirect too" do
    entry = article("First")
    post "/cp/collections/articles/entries/#{entry.id}/trash", params: { entry: { force: true, redirect_to: "/articles" } }

    assert entry.reload.trashed?
    assert_equal [ [ entry.uri, "/articles", 301 ] ], Nibble::Records::Redirect.pluck(:from, :to, :status)
  end
end
