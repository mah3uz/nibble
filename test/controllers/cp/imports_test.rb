require "test_helper"

class Nibble::Cp::ImportsTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper
  include ActiveJob::TestHelper

  setup do
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    sign_in_as users(:editor)
  end
  teardown { Rails.cache = @cache }

  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["props"]

  def upload(text, resource: "collections.articles")
    file = Tempfile.new([ "list", ".csv" ]).tap { |io| io.write(text) && io.rewind }
    post "/cp/imports", params: { resource:, file: Rack::Test::UploadedFile.new(file.path, "text/csv") }
  end

  test "a file is matched, checked and then imported in the background" do
    get "/cp/collections/articles"
    get props["listing"]["import_url"]
    assert_response :success

    upload("Name,Title,Summary\nx,First,Words\n")
    import = response.location
    get import
    assert_equal [ "matching", { "1" => "title", "2" => "summary" } ], props.values_at("stage", "mapping")
    assert_equal [ "x" ], props["headers"].first["samples"]

    perform_enqueued_jobs { patch import, params: { mapping: { "1" => "title", "2" => "summary" }, key: "title" } }
    get import
    assert_equal [ "checked", 1 ], [ props["stage"], props["report"]["added"] ]
    assert_empty Nibble::Records::Entry.all

    perform_enqueued_jobs { patch import, params: { confirm: "1" } }
    get import
    assert_equal "done", props["stage"]
    assert_equal "Words", Nibble::Records::Entry.find_by!(title: "First").values["summary"]

    perform_enqueued_jobs { patch import, params: { confirm: "1" } }
    assert_equal 1, Nibble::Records::Entry.count, "pressing Import twice adds nothing twice"
  end

  test "a file that isn't a list says so, and somebody else's file can't be opened" do
    upload("Title\n")
    follow_redirect!
    assert_match "no rows", props["errors"]["file"].to_s

    upload("Title\nFirst\n")
    import = response.location
    sign_in_as users(:admin)
    get import
    assert_response :not_found
  end

  test "importing takes the right to create or edit" do
    users(:editor).roles.each { |role| role.update!(abilities: %w[entries.articles.view]) }
    get "/cp/collections/articles"
    assert_nil props["listing"]["import_url"]
    upload("Title\nFirst\n")
    assert_response :forbidden
  end
end
