require "test_helper"

class Nibble::Cp::ReplacementsTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper
  include ActiveJob::TestHelper

  setup { sign_in_as users(:editor) }

  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["props"]

  test "searching lists each match in its sentence, and replacing leads to a run that can be undone" do
    entry = create_entry("articles", { "title" => "Page", "summary" => "Ask Acme today" })
    get "/cp/find-replace", params: { find: "acme", replace: "Bolt", in: [ "collections.articles" ] }
    group = props["found"]["groups"].sole
    assert_equal [ "Ask ", "Acme", " today" ], group["matches"].sole.values_at("before", "match", "after")

    perform_enqueued_jobs { post "/cp/find-replace", params: { find: "acme", replace: "Bolt", matches: { group["key"] => [ group["matches"].sole["key"] ] } } }
    follow_redirect!
    assert_equal [ "done", 1, true ], props["run"].values_at("status", "changed", "undoable")
    assert_equal "Ask Bolt today", entry.reload.values["summary"]

    perform_enqueued_jobs { post "#{props['run']['url']}/undo" }
    assert_equal "Ask Acme today", entry.reload.values["summary"]
  end

  test "an unsafe link is refused even when the form is skipped" do
    post "/cp/find-replace", params: { find: "/old", replace: "javascript:alert(1)", links: "1", matches: { "entry:1" => [ "a" ] } }
    assert_response :bad_request
    assert_equal 0, Nibble::Records::TextReplacement.count
  end

  test "a run belongs to whoever started it" do
    run = Nibble::Records::TextReplacement.create!(user: users(:editor), search: { "find" => "a" }, matches: {})
    sign_in_as users(:admin)
    get "/cp/find-replace/#{run.id}"
    assert_response :not_found
  end

  test "someone who may edit nothing can't open it" do
    users(:editor).roles.each { |role| role.update!(abilities: %w[entries.articles.view]) }
    get "/cp/find-replace"
    assert_response :forbidden
  end
end
