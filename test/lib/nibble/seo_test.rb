require "test_helper"

class Nibble::SeoTest < ActiveSupport::TestCase
  def description(page) = Nibble::Seo.new(page:, site: { "globals" => { "seo" => { "default_description" => "The site." } } }, kind: :entry, url: "/").to_h["description"]

  test "a page is described by what it says about itself before the site's default, so pages don't all look alike in search results" do
    assert_equal "Written for search", description("seo" => { "description" => "Written for search" }, "excerpt" => "Short", "description" => "Long")
    assert_equal "Short", description("excerpt" => "Short", "description" => "Long")
    assert_equal "Long", description("excerpt" => "", "description" => "Long")
    assert_equal "The site.", description({})
  end

  test "rich text is passed over, since a description with tags in it shows them" do
    assert_equal "The site.", description("description" => "<p>Long</p>")
  end
end
