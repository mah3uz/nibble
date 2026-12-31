require "test_helper"

class Nibble::Cp::NavigationTest < ActiveSupport::TestCase
  def sidebar(values) = Nibble::Config.new({ "sidebar" => values }).sidebar
  def content(user, values) = Nibble::Cp::Navigation.for(user, sidebar: sidebar(values)).select { |section| section["handle"].start_with?("content") }
  def titles(sections) = sections.to_h { |section| [ section["label"], section["items"].map { |item| item["url"].split("/").last } ] }
  def everything = titles(content(users(:admin), nil))["Content"]

  test "with nothing arranged, all content is under one heading, collections first, then the library and assets" do
    assert_equal [ *Nibble.schema.collections.map(&:handle), *Nibble.schema.taxonomies.map(&:handle), "library", "media" ], everything
  end

  test "a site groups and orders its content, and what it doesn't name joins the first group so nothing new is lost" do
    arranged = titles(content(users(:admin), { "sections" => [ { "title" => "Write", "items" => %w[collections.posts] },
      { "title" => "Library", "items" => %w[assets collections.pages] } ] }))

    assert_equal %w[Write Library], arranged.keys
    assert_equal %w[media pages], arranged["Library"]
    assert_equal "posts", arranged["Write"].first
    assert_equal everything.sort, arranged.values.flatten.sort
  end

  test "a hidden list leaves the sidebar but is still offered to search, for those who may see it" do
    hiding = { "hidden" => %w[collections.posts] }

    assert_not_includes titles(content(users(:admin), hiding))["Content"], "posts"
    assert_equal [ "/cp/collections/posts" ], Nibble::Cp::Navigation.hidden(users(:admin), sidebar: sidebar(hiding)).map { |item| item["url"] }
    users(:author).roles.each { |role| role.update!(abilities: %w[entries.pages.view]) }
    assert_empty Nibble::Cp::Navigation.hidden(users(:author).reload, sidebar: sidebar(hiding))
  end

  test "arranging never shows what a role can't, and a group left empty isn't drawn" do
    users(:author).roles.each { |role| role.update!(abilities: %w[entries.posts.view]) }

    arranged = content(users(:author).reload, { "sections" => [ { "title" => "Pages", "items" => %w[collections.pages] }, { "title" => "Blog", "items" => %w[collections.posts] } ] })
    assert_equal({ "Blog" => %w[posts] }, titles(arranged))
  end

  test "a name that doesn't exist or is listed twice is a problem the check reports" do
    problems = Nibble::Cp::Navigation.sidebar_problems(Nibble.schema, sidebar({ "sections" => [ { "title" => "A", "items" => %w[collections.nope assets] } ], "hidden" => %w[assets] }))

    assert_equal 2, problems.size
    assert_match "'collections.nope', which doesn't exist", problems.first
    assert_match "'assets' more than once", problems.last
  end

  test "a sidebar of the wrong shape is refused with where the mistake is" do
    [ [ "Content" ], { "section" => [] }, { "sections" => [ { "items" => %w[assets] } ] } ].each do |values|
      assert_match "sidebar", assert_raises(Nibble::ConfigError) { sidebar(values) }.message
    end
  end
end
