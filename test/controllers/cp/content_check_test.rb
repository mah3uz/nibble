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
    links = props["groups"].find { |group| group["kind"] == "link" }
    assert_equal [ false, 1, "Links" ], [ props["running"], links["total"], links["rows"].first["title"] ]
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
