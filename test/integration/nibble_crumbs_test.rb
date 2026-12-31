require "test_helper"

class NibbleCrumbsTest < ActionDispatch::IntegrationTest
  QUERY_BUDGET = 15

  setup do
    # Crumbs' demo content is imported against crumbs' own blueprints, so the site's schema stays out of it.
    Nibble.config = Nibble::Config.new(Nibble.config_values.merge("theme" => "crumbs"),
      site_schema_path: Rails.root.join("test/nibble_themes/no_site_schema"))
    Nibble.reset_schema!
    Nibble.boot!
    Nibble::PageCache.store = ActiveSupport::Cache::MemoryStore.new
    [ Nibble::Records::Entry, Nibble::Records::Term, Nibble::Records::GlobalSet, Nibble::Records::NavigationTree ].each(&:delete_all)
    report = Nibble::Packages::Importer.new(Nibble::STARTER_CONTENT).call
    assert report.ok?, report.errors.join("\n")
    Nibble::Events.dispatch_pending
    Nibble::PageCache.store.clear
  end

  teardown do
    Nibble::PageCache.store = nil
    Nibble.config = nil
    Nibble.reset_schema!
    Nibble::Search.rebuild
  end

  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)
  def text = Nokogiri::HTML(response.body).text

  test "the demo package is a complete site: every page type renders inside the query budget" do
    {
      "/" => "theme/home", "/blog" => "theme/posts/index", "/blog/the-first-crumb" => "theme/posts/show",
      "/about" => "theme/about", "/search" => "theme/search", "/topics" => "theme/topics/index",
      "/topics/slow-work" => "theme/topics/show", "/authors/mo-ferris" => "theme/authors/show"
    }.each do |path, component|
      get path
      assert_response :success, path
      assert_equal component, props["component"], path
      assert_operator response.headers["X-Nibble-Queries"].to_i, :<=, QUERY_BUDGET, "#{path} ran #{response.headers['X-Nibble-Queries']} queries"
    end
  end

  test "the home page shows the newest article, more articles and every topic" do
    get "/"
    page = props["props"]

    assert_equal "Crumbs left by people who make things", page["page"]["title"]
    assert_equal [ "The week I renamed one thing" ], page["featured"].map { |post| post["title"] }
    assert_equal 5, page["recent"].size
    assert_equal [ "Reading", "Slow work", "Tools" ], page["topics"].map { |topic| topic["title"] }
    assert_equal [ "Archive", "Topics", "About" ], page["site"]["navigation"]["main"].map { |link| link["title"] }
  end

  test "the site props carry the site's time zone so a theme can show dates on the day they happened" do
    previous = Time.zone
    Time.zone = "Sydney"
    Nibble::PageCache.store.clear
    get "/"

    assert_equal "Australia/Sydney", props["props"]["site"]["time_zone"]
  ensure
    Time.zone = previous
  end

  test "the topic list counts its articles and the home page leaves article bodies out" do
    get "/topics"
    assert props["props"]["topics"].all? { |topic| topic["entries_count"].is_a?(Integer) }
    assert_operator props["props"]["topics"].sum { |topic| topic["entries_count"] }, :>, 0

    get "/"
    page = props["props"]
    assert((page["featured"] + page["recent"]).none? { |post| post.key?("body") })
  end

  test "an article renders its body, byline, topics and related articles" do
    get "/blog/the-week-i-renamed-one-thing"
    page = props["props"]["page"]

    assert_includes page["body"], "<h2>Why bother</h2>"
    assert_equal "Mo Ferris", page["authors"]["title"]
    assert_equal [ "Slow work" ], page["topics"].map { |topic| topic["title"] }
    assert_equal [ "Tools that earned their keep", "Throwing away a feature nobody asked for", "The first crumb" ], props["props"]["related"].map { |post| post["title"] }
  end

  test "page blocks render through their set views" do
    get "/about"
    blocks = props["props"]["page"]["blocks"]

    assert_equal %w[rich_text quote], blocks.map { |block| block["type"] }
    assert_includes blocks.first["text"], "<p>We started Crumbs"
    assert_equal "The house rules", blocks.last["attribution"]
  end

  test "search finds articles by word, with the term highlighted" do
    Nibble::Search.rebuild

    get "/search", params: { q: "changelog" }
    results = props["props"]["results"]["data"]
    assert_equal [ "What a good changelog sounds like" ], results.map { |result| result["title"] }
    assert_includes results.first["search_snippet"], "<mark>"
    assert_equal "posts", results.first["collection"]
  end

  test "the archive paginates, and a topic page lists only its own articles" do
    get "/blog"
    assert_equal 6, props["props"]["posts"]["data"].size

    get "/topics/tools"
    assert_equal [ "Tools that earned their keep", "Throwing away a feature nobody asked for", "What a good changelog sounds like" ].sort,
      props["props"]["posts"]["data"].map { |post| post["title"] }.sort
  end

  test "SEO and the sitemap describe the imported site" do
    get "/blog/the-first-crumb"
    head = Nokogiri::HTML(response.body).at_css("head")
    assert_equal "The first crumb · Crumbs", head.at_css("title").text
    assert_equal "#{Nibble.config.url}/blog/the-first-crumb", head.at_css('link[rel="canonical"]')["href"]

    get "/sitemap-posts.xml"
    assert_equal 6, Nokogiri::XML(response.body).remove_namespaces!.xpath("//url").size
  end

  test "the About page's contact form takes a message on a fresh install, paced from each visit's own timestamp" do
    get "/about"
    contact = props["props"]["contact"]
    assert_nil contact["captcha"], "a form that needs CAPTCHA keys refuses everyone until they are set"
    assert contact["timestamp"].present?

    message = { name: "Ada", email: "ada@example.com", message: "Hello", _nibble_t: contact["timestamp"] }
    travel 5.seconds do
      assert_difference -> { Nibble::Records::FormSubmission.where(form: "contact", status: "received").count } do
        post "/forms/contact", params: message, headers: { "Referer" => "http://www.example.com/about" }
      end
    end

    get "/about"
    assert_not_equal "hit", response.headers["X-Nibble-Cache"]
    assert_not_equal contact["timestamp"], props["props"]["contact"]["timestamp"]
  end

  test "an unknown path renders the theme's own 404" do
    get "/no-such-crumb"
    assert_response :not_found
    assert_equal "theme/errors/404", props["component"]
    assert_equal 3, props["props"]["latest"].size
  end

  def change(record, action, attrs)
    result = Nibble::Lifecycle.call(record, action, attrs, actor: Nibble::Principal.system)
    assert result.ok?, result.errors.inspect
    Nibble::Events.dispatch_pending
  end

  test "the Footer menu takes headings, so a footer can be drawn as titled columns" do
    footer = Nibble::Records::NavigationTree.find_or_initialize_by(handle: "footer", locale: "en")
    change(footer, :save, "tree" => [
      { "kind" => "heading", "title" => "Read", "children" => [ { "type" => "url", "title" => "Archive", "url" => "/blog" } ] },
      { "kind" => "heading", "title" => "Crumbs", "children" => [ { "type" => "url", "title" => "About", "url" => "/about" } ] }
    ])

    get "/"
    columns = props["props"]["site"]["navigation"]["footer"]
    assert_equal [ [ "heading", nil, "Read" ], [ "heading", nil, "Crumbs" ] ], columns.map { |item| item.values_at("kind", "url", "title") }
    assert_equal [ "/blog" ], columns.first["children"].map { |link| link["url"] }
  end

  test "the menus say which item is the page being read and which section it is in" do
    get "/blog/the-first-crumb"
    archive = props["props"]["site"]["navigation"]["main"].find { |link| link["title"] == "Archive" }
    assert_equal [ false, true ], archive.values_at("current", "in_trail")

    get "/blog"
    archive = props["props"]["site"]["navigation"]["main"].find { |link| link["title"] == "Archive" }
    assert_equal [ true, true ], archive.values_at("current", "in_trail")
  end

  test "a page's Latest posts block lists as many of the newest articles as the editor chose" do
    page = Nibble::Blueprint.for(Nibble.schema.blueprints_for(Nibble.schema.collection("pages")).first)
    assert_equal %w[rich_text quote cta latest_posts], page.field("blocks").config["sets"]["content"]["sets"].keys,
      "crumbs adds the block to the standard ones rather than copying them"

    about = Nibble::Records::Entry.find_by!(collection: "pages", slug: "about")
    blocks = about.data["blocks"] + [ { "id" => "latest", "type" => "latest_posts", "count" => 2, "heading" => "Fresh crumbs" } ]
    change(about, :publish, "blocks" => blocks)
    Nibble::PageCache.store.clear

    get "/about"
    block = props["props"]["page"]["blocks"].last
    assert_equal [ "latest_posts", "Fresh crumbs" ], block.values_at("type", "heading")
    assert_equal [ "The week I renamed one thing", "Tools that earned their keep" ], block["queries"]["posts"].map { |post| post["title"] }
  end

  test "the posts block shows the featured posts, or chosen ones in the editor's order, and only asks for those" do
    first, second = %w[the-first-crumb the-week-i-renamed-one-thing].map { |slug| Nibble::Records::Entry.find_by!(collection: "posts", slug:) }
    change(first, :publish, "featured" => true)
    about = Nibble::Records::Entry.find_by!(collection: "pages", slug: "about")
    blocks = [ { "id" => "a", "type" => "latest_posts", "show" => "featured" },
               { "id" => "b", "type" => "latest_posts", "show" => "chosen", "chosen" => [ first.id.to_s, second.id.to_s ] } ]
    change(about, :publish, "blocks" => blocks)
    Nibble::PageCache.store.clear

    get "/about"
    featured, chosen = props["props"]["page"]["blocks"].map { |block| block["queries"].transform_values { |posts| posts.map { |post| post["title"] } } }
    assert_equal({ "posts" => [], "featured" => [ first.title ], "chosen" => [] }, featured)
    assert_equal({ "posts" => [], "featured" => [], "chosen" => [ first.title, second.title ] }, chosen)
  end
end
