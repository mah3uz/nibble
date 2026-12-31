require "test_helper"

class Nibble::Cp::TabTitleTest < ActionDispatch::IntegrationTest
  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]")&.text || Nokogiri::HTML(response.body).at_css("[data-page]")["data-page"])["props"]

  def name_site(name)
    Nibble::Records::GlobalSet.find_or_initialize_by(handle: "site", locale: "en").tap { |set| set.data = { "name" => name } }.save!(validate: false)
  end

  test "a tab names its site before anyone signs in, so several sites open at once can be told apart" do
    name_site("Tidewater")
    get "/cp/session/new"

    assert_equal "Tidewater", props["cp_site_name"]
    assert_select "title", "Tidewater"
  end

  test "a site without a name is told by its address" do
    name_site("")
    get "/cp/session/new"

    assert_equal URI.parse(Nibble.config.url).host, props["cp_site_name"]
  end
end
