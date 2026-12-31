require "test_helper"

class Nibble::ContentCheckTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  FakePages = Struct.new(:found) do
    def ids(path) = found[path]
  end

  setup do
    schema = @nibble_themes.join("records", "schema")
    schema.join("blueprints/collections/articles/article.yml").write({ "title" => "Article", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "title", "field" => { "type" => "text" } },
      { "handle" => "link", "field" => { "type" => "link" } },
      { "handle" => "story", "field" => { "type" => "rich_text" } },
      { "handle" => "notes", "field" => { "type" => "markdown" } },
      { "handle" => "rows", "field" => { "type" => "grid", "fields" => [ { "handle" => "to", "field" => { "type" => "link" } } ] } },
      { "handle" => "image", "field" => { "type" => "assets", "max_files" => 1 } },
      { "handle" => "texture", "field" => { "type" => "assets", "max_files" => 1, "alt" => "none" } },
      { "handle" => "seo", "field" => { "type" => "seo" } }
    ] } ] } } }.to_yaml)
    Nibble.reset_schema!
  end

  def article(title, values = {}) = publish_entry(create_entry("articles", { "title" => title, "seo" => { "description" => "About #{title}" }, **values })).reload
  def image(name) = create_asset.tap { |asset| asset.update!(filename: name) }
  def found(kind, pages: {}) = Nibble::ContentCheck.new(pages: FakePages.new(pages)).findings.select { |finding| finding["kind"] == kind }
  def linked(text) = [ { "type" => "paragraph", "content" => [ { "type" => "text", "text" => "here", "marks" => [ { "type" => "link", "attrs" => { "href" => text } } ] } ] } ]

  test "a dead link is found wherever it was written" do
    article("Text", "story" => linked("/gone"))
    article("Markdown", "notes" => "See [this](/gone-too) and ![a](/not-a-link)")
    article("Row", "rows" => [ { "to" => "/gone-as-well" } ])

    assert_equal [ [ "Text", "/gone" ], [ "Markdown", "/gone-too" ], [ "Row", "/gone-as-well" ] ], found("link").map { |one| [ one["title"], one["message"][%r{/[\w-]+}] ] }
  end

  test "a link to a page that was taken down names the page" do
    target = article("Old offer")
    article("Home", "link" => "entry::#{target.id}")
    assert_empty found("link")

    lifecycle(target, :unpublish)
    assert_match "“Old offer”", found("link").sole["message"]
  end

  test "links that work aren't reported: pages, redirects, our own files, queries, and anything off the site" do
    target = article("Target")
    Nibble::Records::Redirect.create!(from: "/moved", to: target.uri)
    good = [ target.uri, "#{target.uri}/?a=1", "#{Nibble.config.url.to_s.chomp('/')}#{target.uri}", "/moved", "/sitemap.xml", "https://elsewhere.test/x", "//cdn.example.com/x", "mailto:a@example.com", "tel:123" ]
    article("Links", "rows" => good.map { |href| { "to" => href } })

    assert_empty found("link")
  end

  test "a link to a section is checked against the page visitors get, and nothing is claimed about a page that can't be read" do
    target = article("Target")
    article("Links", "rows" => [ { "to" => "#{target.uri}#prices" }, { "to" => "#{target.uri}#gone" } ])
    here = article("Same page", "story" => linked("#below"))

    assert_equal [ "#gone", "#below" ], found("section", pages: { target.uri => Set["prices"], here.uri => Set[] }).map { |one| one["message"][/#\w+/] }
    assert_empty found("section")
  end

  test "a picture is listed once with the places that show it, unless one gives its own words or it is only decoration" do
    photo, texture = image("photo.png"), image("texture.png")
    article("First", "image" => [ { "asset" => photo.id.to_s } ])
    article("Second", "image" => [ { "asset" => photo.id.to_s } ])
    article("Third", "image" => [ { "asset" => photo.id.to_s, "alt" => "A boat" } ], "texture" => [ { "asset" => texture.id.to_s } ])

    message = found("picture").sole["message"]
    assert_match "First and Second", message
    photo.update!(alt: "A boat")
    assert_empty found("picture")
  end

  test "pages without a description, or sharing one, are listed unless search engines are kept out" do
    article("None", "seo" => {})
    article("Hidden", "seo" => { "noindex" => true })
    article("One", "seo" => { "description" => "Same" })
    article("Two", "seo" => { "description" => "Same" })

    assert_equal %w[None One Two], found("description").pluck("title")
  end

  test "drafts, trash and menus: only what visitors see now, and a menu item to a hidden page is one of those" do
    create_entry("articles", { "title" => "Draft", "link" => "/gone" })
    target = create_entry("docs", { "title" => "Target", "body" => "Text" })
    menu = Nibble::Records::NavigationTree.find_or_initialize_by(handle: "docs_menu", locale: "en")
    assert_empty lifecycle(menu, :save, { "tree" => [ { "type" => "entry", "id" => target.id, "title" => "Our target" } ] }).errors

    assert_equal [ [ "Docs menu", "Our target" ] ], found("link").map { |one| one.values_at("title", "field") }
  end

  test "one address linked in different ways is one problem, and a menu's links can't be replaced from here" do
    article("One", "link" => "/gone")
    article("Two", "notes" => "[a](/gone/)")
    problem = Nibble::ContentCheck.problems(found("link")).sole

    assert_equal [ %w[One Two], "/gone", "/gone" ], [ problem["places"].pluck("title"), problem["find"], problem["redirect"] ]
  end

  test "a link written with the live site's address is checked in a development copy too" do
    was = Nibble.config
    Nibble.config = Nibble::Config.new({ "theme" => was.theme, "url" => "http://localhost:3100", "production_url" => "https://live.test" }, themes_path: @nibble_themes, site_schema_path: was.site_schema_path)
    target = article("Target")
    article("Live", "link" => "https://live.test/gone")
    article("Fine", "rows" => [ { "to" => "https://live.test#{target.uri}" }, { "to" => "https://other.test/gone" } ])

    assert_equal [ "Live" ], found("link").pluck("title")
  ensure
    Nibble.config = was
  end

  test "a record without a title is told from others like it by its first words" do
    entry = article("Gone soon", "image" => [ { "asset" => image("photo.png").id.to_s } ], "notes" => "x")
    entry.update_columns(title: nil, data: entry.data.except("title"))
    assert_match "Shown on Untitled article with", found("picture").sole["message"]

    block = Nibble::Records::LibraryBlock.new(title: "Praise", set_handle: "quote", locale: "en")
    assert_equal "Praise", Nibble::ContentCheck.new(pages: FakePages.new({})).send(:title, block)
  end

  test "search titles that name the site twice, run long or repeat are listed, and one that only mentions the site isn't" do
    Nibble::Records::GlobalSet.find_or_initialize_by(handle: "site", locale: "en").tap { |set| set.data = { "name" => "TLC" } }.save!(validate: false)
    article("Loans | TLC")
    article("How TLC works")
    article("Exact", "seo" => { "title" => "Reviews of TLC", "exact_title" => true })
    article("Long", "seo" => { "title" => "a" * 61 })
    article("Hidden", "seo" => { "title" => "a" * 61, "noindex" => true })
    article("Same")
    article("Other", "seo" => { "title" => "same" })

    titles = found("title").map { |one| [ one["title"], one["message"][/twice|61 characters|same title as \w+/] ] }
    assert_equal [ [ "Loans | TLC", "twice" ], [ "Long", "61 characters" ], [ "Same", "same title as Other" ], [ "Other", "same title as Same" ] ], titles
  end

  test "people see only what they may open" do
    findings = [ { "ability" => "entries.articles.view" }, { "ability" => "globals.seo.edit" } ]
    users(:editor).roles.each { |role| role.update!(abilities: %w[entries.articles.*]) }

    assert_equal %w[entries.articles.view], Nibble::ContentCheck.visible_to(users(:editor), findings).pluck("ability")
  end
end
