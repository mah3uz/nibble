require "test_helper"

# Every page type of a starter-shaped site renders from queries, within the query budget, and is served from the
# page cache until content it depends on changes.
class NibbleSiteTest < ActionDispatch::IntegrationTest
  include NibbleStarterHelper

  QUERY_BUDGET = 15

  setup { seed_starter_site }

  test "every page type renders from its queries within the query budget" do
    pages = {
      "/" => "theme/home", "/blog" => "theme/posts/index", "/blog/grids" => "theme/posts/show", "/about/team" => "theme/pages/show",
      "/topics/design" => "theme/taxonomies/show", "/topics" => "theme/taxonomies/index"
    }
    pages.each do |path, component|
      get path
      assert_response :success, path
      assert_equal component, page_props["component"], path
      assert_operator query_count, :<=, QUERY_BUDGET, "#{path} ran #{query_count} queries"
    end
  end

  test "the blog index paginates live posts with their topics, newest first" do
    get "/blog", params: { page: 2, utm_source: "newsletter" }
    props = page_props["props"]

    assert_equal [ "Grids", "Colour theory" ], props["posts"]["data"].map { |post| post["title"] }
    assert_equal({ "current_page" => 2, "per_page" => 2, "total" => 4, "last_page" => 2 }, props["posts"]["meta"])
    assert_equal [ "Design" ], props["posts"]["data"].first["topics"].map { |topic| topic["title"] }
    assert_equal({ "page" => "2" }, props["site"]["params"], "only declared params reach the view and the cache key")
  end

  # InfiniteScroll finds the next page and where to append from these, so a view that asks to scroll gets them.
  test "a query that scrolls tells Inertia the next page and to append to its data, and one that doesn't says neither" do
    get "/blog"
    first = page_props
    assert_equal "page", first.dig("scrollProps", "posts", "pageName")
    assert_equal 2, first.dig("scrollProps", "posts", "nextPage")
    assert_includes first["mergeProps"], "posts.data"

    get "/blog", params: { page: 2 }
    assert_nil page_props.dig("scrollProps", "posts", "nextPage"), "the last page has nothing after it"

    get "/topics/design"
    assert_nil page_props["scrollProps"]
    assert_nil page_props["mergeProps"]
  end

  test "a post shows related posts through its topics, never itself, plus site globals and navigation" do
    get "/blog/type-scales"
    props = page_props["props"]

    assert_equal "Type scales", props["page"]["title"]
    assert_equal "https://example.test/blog/type-scales", props["page"]["url"]
    assert_equal [ "Remote work", "Grids", "Colour theory" ], props["more"].map { |post| post["title"] }
    assert_equal "Starter", props["site"]["globals"]["site"]["name"]
    assert_equal [ "Blog", "About" ], props["site"]["navigation"]["main"].map { |link| link["title"] }
    assert_equal "/about/team", props["site"]["navigation"]["main"].last["children"].first["url"]
  end

  test "drafts and trashed entries are never public" do
    draft = ok(Nibble::Lifecycle.call(Nibble::Records::Entry.new(collection: "posts"), :create, { "title" => "Secret", "topics" => [ @design.id.to_s ] }, actor: Nibble::Principal.system))

    get draft.uri
    assert_response :not_found
    get "/topics/design"
    assert_not_includes page_props["props"]["posts"]["data"].map { |post| post["title"] }, "Secret"
  end

  test "a second request is served from the page cache with its dependency tags" do
    get "/blog"
    assert_nil response.headers["X-Nibble-Cache"]
    tags = response.headers["Surrogate-Key"].split

    get "/blog"
    assert_equal "hit", response.headers["X-Nibble-Cache"]
    assert_includes tags, "collection:posts"
    assert_includes tags, "entry:#{@blog.id}"
    assert_includes tags, "term:#{@design.id}"
  end

  test "in development a page is cached only while dev:cache is on, or an edited view would keep serving the old page" do
    env, caching = Rails.env, ActionController::Base.perform_caching
    Rails.env = "development"
    ActionController::Base.perform_caching = false
    2.times { get "/blog" }
    assert_nil response.headers["X-Nibble-Cache"]

    ActionController::Base.perform_caching = true
    2.times { get "/blog" }
    assert_equal "hit", response.headers["X-Nibble-Cache"]
  ensure
    Rails.env = env
    ActionController::Base.perform_caching = caching
  end

  test "a cached page answers a client-side visit as Inertia, or the browser shows its error modal" do
    2.times { get "/blog", headers: { "X-Inertia" => "true", "X-Inertia-Version" => ViteRuby.digest } }

    assert_equal "hit", response.headers["X-Nibble-Cache"]
    assert_equal "true", response.headers["X-Inertia"]
    assert_includes response.headers["Vary"], "X-Inertia", "a shared cache must not hand the JSON to a full page load"
    assert_equal "theme/posts/index", response.parsed_body["component"]
  end

  test "a partial reload is never cached as the page, or the next visit would lose every other prop" do
    inertia = { "X-Inertia" => "true", "X-Inertia-Version" => ViteRuby.digest }
    get "/blog", headers: inertia.merge("X-Inertia-Partial-Component" => "theme/posts/index", "X-Inertia-Partial-Data" => "posts")
    assert_not response.parsed_body["props"].key?("site")

    get "/blog", headers: inertia
    assert response.parsed_body["props"].key?("site"), "a full visit needs the whole page"
  end

  test "a cached page answers a full load as HTML, never marked as Inertia" do
    2.times { get "/blog" }

    assert_equal "hit", response.headers["X-Nibble-Cache"]
    assert_nil response.headers["X-Inertia"]
    assert_includes response.headers["Vary"], "X-Inertia"
  end

  test "a chosen register is rendered into the shell, so the first paint already matches it" do
    get "/blog"
    assert_no_match(/data-theme/, response.body, "a visitor who has chosen nothing gets their system preference")

    get "/blog", headers: { "Cookie" => "nibble_theme=dark" }

    assert_match(/<html[^>]+data-theme="dark"/, response.body,
      "the choice lives in a cookie so the server can honour it before any script runs, and the flash goes")
  end

  test "one visitor's chosen register is never served to another from the cache" do
    get "/blog", headers: { "Cookie" => "nibble_theme=dark" }
    assert_match(/data-theme="dark"/, response.body)

    get "/blog", headers: { "Cookie" => "nibble_theme=light" }

    assert_match(/data-theme="light"/, response.body,
      "the register is rendered into the HTML, so it has to be part of what the page is cached against")
  end

  test "a cookie naming anything but a register is ignored, because the value reaches an attribute" do
    get "/blog", headers: { "Cookie" => "nibble_theme=#{CGI.escape('"><script>alert(1)</script>')}" }

    assert_no_match(/<script>alert/, response.body)
    assert_no_match(/data-theme/, response.body)
  end

  test "publishing purges exactly the pages that depend on the change" do
    %w[/blog?page=2 /topics/culture /about/team].each { |path| get path }

    grids = @posts[1]
    ok Nibble::Lifecycle.call(grids, :save, { "title" => "Grids, revisited" }, actor: Nibble::Principal.system)
    ok Nibble::Lifecycle.call(grids.reload, :publish, actor: Nibble::Principal.system)
    Nibble::Events.dispatch_pending

    get "/blog?page=2"
    assert_nil response.headers["X-Nibble-Cache"], "the blog lists posts, so it must re-render"
    assert_includes page_props["props"]["posts"]["data"].map { |post| post["title"] }, "Grids, revisited"
    get "/topics/culture"
    assert_nil response.headers["X-Nibble-Cache"], "queries over posts are tagged with the collection"
    get "/about/team"
    assert_equal "hit", response.headers["X-Nibble-Cache"], "an unrelated page stays cached"
  end

  test "saving a draft of a live post leaves every cached page alone" do
    get "/blog"
    ok Nibble::Lifecycle.call(@posts.first, :save, { "title" => "Not yet" }, actor: Nibble::Principal.system)
    Nibble::Events.dispatch_pending

    get "/blog"
    assert_equal "hit", response.headers["X-Nibble-Cache"]
  end

  test "signed-in visitors always get a fresh render" do
    sign_in_as users(:editor)
    get "/blog"
    get "/blog"
    assert_nil response.headers["X-Nibble-Cache"]
  end

  test "case and trailing-slash variants 301 to the canonical URI, keeping the query" do
    get "/Blog/Grids/?ref=x"
    assert_redirected_to "/blog/grids?ref=x"
    assert_response :moved_permanently
  end

  test "an unknown path renders the theme's 404 and is logged for redirect suggestions" do
    2.times { get "/no-such-page", headers: { "HTTP_REFERER" => "https://elsewhere.test/" } }

    assert_response :not_found
    assert_equal "theme/errors/404", page_props["component"]
    log = Nibble::Records::NotFound.find_by!(path: "/no-such-page")
    assert_equal [ 2, "https://elsewhere.test/" ], [ log.hits, log.referrer ]
  end

  test "the 404 view receives the queries its sidecar declares" do
    themes = Pathname(Dir.mktmpdir("nibble-errors"))
    FileUtils.cp_r(Nibble.config.theme_path, themes.join("starter"))
    use_nibble_starter(themes_path: themes)
    sidecar = themes.join("starter/views/errors/404.yml")
    sidecar.dirname.mkpath
    sidecar.write("recent:\n  from: entries:posts\n  limit: 2\n")
    get "/no-such-page"

    assert_response :not_found
    assert_equal 2, page_props["props"]["recent"].size
    assert page_props["props"]["seo"]
  ensure
    FileUtils.rm_rf(themes) if themes
  end

  test "a render failure falls back to the theme's 500 page and is never cached" do
    Nibble::Presenter.define_singleton_method(:new) { |**| raise "view query exploded" }
    begin
      get "/blog"
    ensure
      Nibble::Presenter.singleton_class.remove_method(:new)
    end
    assert_response :internal_server_error
    assert_equal "theme/errors/500", page_props["component"]
    assert_nil page_props["props"]["site"], "an error page that cannot load the site's props still renders, without them"

    get "/blog"
    assert_response :success
    assert_nil response.headers["X-Nibble-Cache"]
  end

  test "the 500 page gets the site's shared props so it looks like the rest of the site" do
    original = Nibble::Presenter.method(:new)
    calls = 0
    Nibble::Presenter.define_singleton_method(:new) { |**args| (calls += 1) == 1 ? raise("view query exploded") : original.call(**args) }
    begin
      get "/blog"
    ensure
      Nibble::Presenter.singleton_class.remove_method(:new)
    end
    assert_response :internal_server_error
    assert_equal "theme/errors/500", page_props["component"]
    assert page_props["props"]["site"], "site props are present"
    assert page_props["props"]["seo"]
  end

  test "redirect rules run before routing: exact, wildcard, query kept, hits counted" do
    exact = Nibble::Records::Redirect.create!(from: "/old-blog", to: "/blog")
    Nibble::Records::Redirect.create!(from: "/archive/*", to: "/blog/*", status: 308)

    get "/old-blog?page=2"
    assert_redirected_to "/blog?page=2"
    get "/archive/grids"
    assert_response 308
    assert_equal "/blog/grids", response.location
    assert_equal 1, exact.reload.hits
  end

  test "each set instance gets its own sidecar results, and the view gets its collection layout" do
    about = Nibble::Records::Entry.find(@about.id)
    ok Nibble::Lifecycle.call(about, :save, { "blocks" => [ { "type" => "quote", "quote" => "Less, but better." } ] }, actor: Nibble::Principal.system)
    ok Nibble::Lifecycle.call(about.reload, :publish, actor: Nibble::Principal.system)

    get "/about"
    props = page_props["props"]
    assert_equal "default", props["layout"]
    block = props["page"]["blocks"].first
    assert_equal "Less, but better.", block["quote"]
    assert_equal [ "Type scales" ], block["queries"]["latest"].map { |post| post["title"] }
  end
end
