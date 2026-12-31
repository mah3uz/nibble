require "test_helper"

class Nibble::Cp::SettingsRevisionsTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper

  setup { sign_in_as users(:admin) }

  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["props"]
  def settings(values) = lifecycle(Nibble::Records::GlobalSet.find_or_initialize_by(handle: "company", locale: "en"), :save, values).record
  def history(kind, handle) = get("/cp/#{kind}/#{handle}/en/revisions").then { response.parsed_body }

  def company_settings
    path = @nibble_themes.join("site_schema/globals/company.yml")
    path.dirname.mkpath
    path.write({ "schema" => 1, "title" => "Company", "blueprint" => { "title" => "Company", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "phone", "field" => { "type" => "text" } }, { "handle" => "key", "field" => { "type" => "secret" } },
      { "handle" => "services", "field" => { "type" => "grid", "fields" => [ { "handle" => "name", "field" => { "type" => "text" } }, { "handle" => "token", "field" => { "type" => "secret" } } ] } }
    ] } ] } } } }.to_yaml)
    Nibble.reset_schema!
  end

  test "yesterday's settings can be seen and put back, live at once" do
    company_settings
    settings("phone" => "555 0100")
    record = settings("phone" => "555 0199")

    get "/cp/globals/company/edit"
    assert_equal "/cp/globals/company/en/revisions", props["urls"]["versions"]

    found = history("globals", "company")
    assert_equal({ "label" => "Phone", "from" => "555 0100", "to" => "555 0199" }, found["versions"].first["changes"]["phone"])
    assert found["record"]["at_once"], "the person is told it goes live straight away"

    post "/cp/globals/company/en/revisions/#{found['versions'].last['id']}/restore", params: { lock_version: record.lock_version }
    assert_equal "555 0100", record.reload.data["phone"]
    assert_equal 3, record.revisions.count, "what was replaced can be put back in turn"
  end

  test "a secret never reaches the history, and is kept when an earlier version is restored" do
    company_settings
    settings("key" => { "plain" => "first-key" }, "services" => [ { "name" => "Maps", "token" => { "plain" => "row-key" } } ])
    record = settings("key" => { "plain" => "second-key" })
    ciphertexts = [ record.revisions.map { |revision| revision.data["key"] }, record.data.dig("services", 0, "token") ].flatten

    found = history("globals", "company")
    ciphertexts.each { |ciphertext| assert_not_includes response.body, ciphertext }
    assert_includes response.body, "kept secret"

    post "/cp/globals/company/en/revisions/#{found['versions'].last['id']}/restore", params: { lock_version: found["record"]["lock_version"] }
    assert_equal "first-key", Nibble::Secrets.global("company", "key")
  end

  test "a menu's history reads as an outline, and restoring one brings the links back" do
    menu = Nibble::Records::NavigationTree.find_or_initialize_by(handle: "main", locale: "en")
    lifecycle(menu, :save, "tree" => [ { "type" => "url", "title" => "Home", "url" => "/", "children" => [ { "type" => "url", "title" => "Team", "url" => "/team" } ] } ])
    lifecycle(menu, :save, "tree" => [])

    found = history("navigation", "main")
    assert_equal({ "label" => "Menu", "from" => "Home (/)\n  Team (/team)", "to" => "" }, found["versions"].first["changes"]["tree"])

    post "/cp/navigation/main/en/revisions/#{found['versions'].last['id']}/restore", params: { lock_version: found["record"]["lock_version"] }
    assert_equal %w[Home], menu.reload.tree.pluck("title")
  end

  test "history needs the same permission as the settings, and Integrations asks for the password" do
    company_settings
    settings("phone" => "555 0100")
    lifecycle(Nibble::Records::GlobalSet.new(handle: "integrations", locale: "en"), :save, "mail_from_name" => "Site")
    Nibble::Current.session.update!(elevated_at: 20.minutes.ago)
    get "/cp/globals/integrations/en/revisions", as: :json
    assert_response :forbidden

    sign_in_as users(:author)
    get "/cp/globals/company/en/revisions", as: :json
    assert_response :forbidden
  end
end
