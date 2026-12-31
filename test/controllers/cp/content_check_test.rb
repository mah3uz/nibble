require "test_helper"

class Nibble::Cp::ContentCheckTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper
  include ActiveJob::TestHelper

  setup do
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end
  teardown { Rails.cache = @cache }

  def image(name) = create_asset.tap { |asset| asset.update!(filename: name) }
  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["props"]

  test "opening it starts one check, and the result is there when it is done" do
    sign_in_as users(:editor)
    assert_enqueued_jobs(1, only: Nibble::Jobs::CheckContent) { 2.times { get "/cp/content-check" } }
    assert props["running"]

    publish_entry(create_entry("articles", { "title" => "Links", "blocks" => [ { "type" => "rich_text", "text" => [ { "type" => "paragraph", "content" => [ { "type" => "text", "text" => "x", "marks" => [ { "type" => "link", "attrs" => { "href" => "/gone" } } ] } ] } ] } ] }))
    perform_enqueued_jobs(only: Nibble::Jobs::CheckContent)
    assert_no_enqueued_jobs(only: Nibble::Jobs::CheckContent) { get "/cp/content-check" }
    assert_equal [ false, "link", 1 ], [ props["running"], props["kind"], props["tabs"].find { |tab| tab["kind"] == "link" }["total"] ]
    assert_equal "Links", props["rows"].sole["places"].sole["title"]
  end

  def found(kind, target = nil, title: "Page", **more)
    { "kind" => kind, "title" => title, "field" => "Text", "message" => "Problem with #{target || title}", "url" => "/cp/x", "ability" => "entries.articles.view", "target" => target, **more.stringify_keys }.compact
  end

  def store(*findings) = Rails.cache.write(Nibble::ContentCheck::KEY, { "at" => Time.current, "findings" => findings })

  test "a list longer than one page can be read to its end, and the kind is in the address" do
    store(*Array.new(230) { |number| found("description", title: "Page #{number}") }, found("picture"))
    sign_in_as users(:editor)

    get "/cp/content-check"
    assert_equal "picture", props["kind"]
    titles = (1..10).flat_map { |page| get("/cp/content-check", params: { kind: "description", page:, per_page: 25 }) && props["rows"].map { |row| row["places"].sole["title"] } }
    assert_equal 230, titles.uniq.size
    assert_equal 230, props["pagination"]["total"]
    get "/cp/content-check", params: { kind: "nothing", page: 99 }
    assert_equal [ "picture", 1 ], [ props["kind"], props["pagination"]["page"] ]
  end

  test "links to one address are one problem, with what can put them all right" do
    store(*%w[A B].map { |title| found("link", "/gone", title:, replaceable: true) }, found("link", "/menu-only", replaceable: false), found("section", "/a#b", replaceable: true))
    sign_in_as users(:editor)
    get "/cp/content-check"

    first, menu = props["rows"]
    assert_equal [ %w[A B], "/gone", "/gone" ], [ first["places"].pluck("title"), first["find"], first["redirect"] ]
    assert_equal [ nil, "/menu-only" ], menu.values_at("find", "redirect")
    get "/cp/content-check", params: { kind: "section" }
    assert_equal [ "/a#b", nil ], props["rows"].sole.values_at("find", "redirect")
  end

  test "a redirect added since the last check starts another, so what it fixed goes from the list" do
    store(found("link", "/gone"))
    sign_in_as users(:editor)
    assert_no_enqueued_jobs(only: Nibble::Jobs::CheckContent) { get "/cp/content-check" }
    travel(1.minute) do
      Nibble::Records::Redirect.create!(from: "/gone", to: "/here")
      assert_enqueued_jobs(1, only: Nibble::Jobs::CheckContent) { get "/cp/content-check" }
    end
  end

  test "it is for people who edit content" do
    users(:editor).roles.each { |role| role.update!(abilities: %w[forms.contact.view]) }
    sign_in_as users(:editor)
    get "/cp/content-check"
    assert_response :forbidden
  end

  test "the library lists pictures without alt text" do
    sign_in_as users(:editor)
    image("bare.png")
    image("described.png").update!(alt: "A boat")
    get "/cp/media?alt=missing"
    assert_equal %w[bare.png], props["listing"]["rows"].pluck("filename")
  end
end
