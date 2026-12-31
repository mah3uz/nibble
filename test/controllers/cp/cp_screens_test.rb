require "test_helper"

class Nibble::Cp::CpScreensTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper

  setup { sign_in_as users(:editor) }

  def props = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["props"]
  def component = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)["component"]

  test "globals are edited per set through the lifecycle" do
    get "/cp/globals"
    assert_includes props["sets"].map { |set| set["handle"] }, "site"

    get "/cp/globals/site/edit"
    assert_equal "cp/globals/Edit", component

    patch "/cp/globals/site", params: { global: { name: "Nibble Demo" } }
    assert_equal "Nibble Demo", Nibble::Records::GlobalSet.find_by!(handle: "site").data["name"]
  end

  test "a global set's first save creates it, because the editor posts when no record exists yet" do
    post "/cp/globals/integrations", params: { global: { captcha_site_key: "site-key" } }

    assert_equal "site-key", Nibble::Records::GlobalSet.find_by!(handle: "integrations").data["captcha_site_key"]
  end

  test "a global never saved opens with its defaults, and once saved shows only what it holds" do
    get "/cp/globals/integrations/edit"
    assert_equal 0.5, props.dig("values", "recaptcha_min_score")

    post "/cp/globals/integrations", params: { global: { recaptcha_min_score: "" } }
    get "/cp/globals/integrations/edit"
    assert_nil props.dig("values", "recaptcha_min_score")
  end

  test "Integrations asks for the password again, because what it holds runs on every live page" do
    Nibble::Current.session.update!(elevated_at: 20.minutes.ago)

    get "/cp/globals/integrations/edit"
    assert_equal "cp/Confirm", component
    post "/cp/globals/integrations", params: { global: { mail_from_name: "Tidewater" } }
    assert_nil Nibble::Records::GlobalSet.find_by(handle: "integrations")&.data&.dig("mail_from_name")

    get "/cp/globals/site/edit"
    assert_equal "cp/globals/Edit", component, "other globals don't"
  end

  test "an invalid global reports its error and saves nothing" do
    patch "/cp/globals/site", params: { global: { name: "" } }
    assert_match "required", session[:inertia_errors].with_indifferent_access[:name]
    assert_nil Nibble::Records::GlobalSet.find_by(handle: "site")
  end

  test "the navigation builder lists linkable records and saves a tree" do
    doc = create_entry("docs", { "title" => "Guide", "body" => "Body" })
    lifecycle(doc, :submit)
    lifecycle(doc.reload, :approve)
    lifecycle(doc.reload, :publish)

    get "/cp/navigation/docs_menu/edit"
    assert_equal [ doc.id ], props["records"].map { |record| record["id"] }
    assert_equal [ "entry", "docs", "Docs" ], props["records"].first.values_at("type", "group", "group_title"),
      "the link editor offers one link type per collection, named by its title"

    patch "/cp/navigation/docs_menu", params: { tree: [ { title: "Guide", link: { type: "entry", id: doc.id }, children: [] } ] }
    tree = Nibble::Records::NavigationTree.find_by!(handle: "docs_menu")
    assert_equal [ [ "entry", doc.id ] ], tree.tree.map { |node| [ node["type"], node["id"] ] }
  end

  test "a link the navigation doesn't allow is refused" do
    article = create_entry("articles", { "title" => "Not allowed here" })

    patch "/cp/navigation/docs_menu", params: { tree: [ { title: "Nope", link: { type: "entry", id: article.id }, children: [] } ] }
    assert_match "can't link to", session[:inertia_errors].with_indifferent_access[:tree]
  end

  test "trash lists deleted records, restores them and purges for good" do
    entry = create_entry("articles", { "title" => "Gone" })
    lifecycle(entry, :trash)

    get "/cp/trash"
    assert_equal [ "Gone" ], props.dig("listing", "rows").map { |row| row["title"] }

    post "/cp/trash/entry-#{entry.id}/restore"
    assert_not entry.reload.trashed?

    lifecycle(entry.reload, :trash)
    delete "/cp/trash/entry-#{entry.id}/purge"
    assert_not Nibble::Records::Entry.exists?(entry.id)
  end

  test "a live record can't be deleted for good by naming it in a trash address" do
    entry = create_entry("articles", { "title" => "Live" })

    delete "/cp/trash/entry-#{entry.id}/purge"
    assert_response :not_found
    post "/cp/actions", params: { resource: "trash.entries", handle: "purge", ids: [ entry.id ] }
    assert_response :not_found
    assert Nibble::Records::Entry.exists?(entry.id)
  end

  test "a page and the pages under it are restored together, the page first" do
    parent = create_entry("docs", { "title" => "Parent" })
    child = create_entry("docs", { "title" => "Child", "parent_id" => parent.id })
    [ child, parent ].each { |entry| lifecycle(entry, :trash) }

    post "/cp/actions", params: { resource: "trash.entries", handle: "restore", ids: [ child.id, parent.id ] }
    assert_equal "2 entries restored.", flash[:notice]
    assert_equal [ false, false ], [ parent, child ].map { |entry| entry.reload.trashed? }
  end

  test "what can't be restored is named, and the rest is restored" do
    taken = create_entry("articles", { "title" => "Taken", "slug" => "taken" })
    lifecycle(taken, :trash)
    create_entry("articles", { "title" => "New owner", "slug" => "taken" })
    free = create_entry("articles", { "title" => "Free" })
    lifecycle(free, :trash)

    post "/cp/actions", params: { resource: "trash.entries", handle: "restore", ids: [ taken.id, free.id ] }
    assert_equal "1 of 2 entries restored.", flash[:notice]
    assert_match(/\ATaken: /, flash[:alert])
    assert taken.reload.trashed?
    assert_not free.reload.trashed?
  end

  test "emptying the trash deletes every item of the kind shown and leaves the other kinds" do
    entries = 30.times.map { |n| create_entry("articles", { "title" => "Gone #{n}" }) }
    term = create_term("Tag gone")
    [ *entries, term ].each { |record| lifecycle(record, :trash) }
    kept = create_entry("articles", { "title" => "Kept" })

    post "/cp/actions", params: { resource: "trash.entries", handle: "empty" }
    assert_equal "30 entries deleted for good.", flash[:notice]
    assert_equal [ kept.id ], Nibble::Records::Entry.where(collection: "articles").ids
    assert term.reload.trashed?
  end

  test "deleting the last page of the trash shows the page before it, not an empty one" do
    26.times { |n| lifecycle(create_entry("articles", { "title" => "Gone #{n}" }), :trash) }

    get "/cp/trash", params: { page: 3 }
    assert_equal [ 2, 1 ], [ props.dig("listing", "pagination", "page"), props.dig("listing", "rows").size ]
  end

  test "a deleted page beyond the first screen of the trash is still reachable, one kind at a time" do
    entries = 30.times.map { |n| create_entry("articles", { "title" => "Gone #{n}" }) }
    entries.each { |entry| lifecycle(entry, :trash) }
    Nibble::Records::Entry.where(id: entries.first.id).update_all(deleted_at: 1.year.ago)

    get "/cp/trash"
    assert_equal "entries", props.dig("listing", "filters", 0, "value")
    assert_equal 30, props.dig("listing", "pagination", "total")
    assert_equal 25, props.dig("listing", "rows").size

    get "/cp/trash", params: { page: 2 }
    assert_includes props.dig("listing", "rows").map { |row| row["title"] }, "Gone 0"
  end

  test "the trash opens on the first kind that has anything, and a kind can be chosen" do
    entry = create_entry("articles", { "title" => "Entry gone" })
    lifecycle(entry, :trash)
    term = create_term("Tag gone")
    lifecycle(term, :trash)

    get "/cp/trash", params: { kind: "terms" }
    assert_equal [ term.title ], props.dig("listing", "rows").map { |row| row["title"] }
    assert_equal [ "terms" ], [ props.dig("listing", "filters", 0, "value") ]
  end

  test "missing pages are dismissed together" do
    3.times { |n| Nibble::Records::NotFound.record("/missing-#{n}") }
    keep, *rest = Nibble::Records::NotFound.order(:path).to_a

    post "/cp/actions", params: { resource: "not_found", handle: "dismiss", ids: rest.map(&:id) }
    assert_equal "2 missing pages dismissed.", flash[:notice]
    assert_equal [ keep ], Nibble::Records::NotFound.all.to_a
  end

  test "the 404 monitor pages past the first screen and finds a path by search" do
    30.times { |n| Nibble::Records::NotFound.record("/missing-#{n}") }
    Nibble::Records::NotFound.record("/rare-one")
    Nibble::Records::NotFound.where(path: "/rare-one").update_all(hits: 1)

    get "/cp/404s"
    assert_equal 31, props.dig("listing", "pagination", "total")
    assert_equal 25, props.dig("listing", "rows").size

    get "/cp/404s", params: { q: "RARE" }
    assert_equal [ "/rare-one" ], props.dig("listing", "rows").map { |row| row["path"] }
  end

  test "redirects are managed from the CP and stay single-hop" do
    post "/cp/redirects", params: { redirect: { from: "/old", to: "/new", status: 301 } }
    assert_equal "/new", Nibble::Records::Redirect.find_by!(from: "/old").to

    post "/cp/redirects", params: { redirect: { from: "/new", to: "/newest", status: 301 } }
    assert_equal "/newest", Nibble::Records::Redirect.find_by!(from: "/old").to, "chains collapse on save"

    post "/cp/redirects", params: { redirect: { from: "/newest", to: "/old", status: 301 } }
    assert_match "loop", session[:inertia_errors].with_indifferent_access[:to]
  end

  test "the 404 monitor lists missing paths for redirect suggestions" do
    Nibble::Records::NotFound.record("/gone", referrer: "https://example.test/")

    get "/cp/404s"
    assert_equal [ "/gone" ], props.dig("listing", "rows").map { |row| row["path"] }

    delete "/cp/404s/#{Nibble::Records::NotFound.find_by!(path: '/gone').id}"
    assert_equal 0, Nibble::Records::NotFound.count
  end

  test "utilities report schema problems, search indexes and system counts" do
    create_entry("articles", { "title" => "Counted" })

    get "/cp/utilities/search"
    assert_includes props["search"]["indexes"].map { |index| index["handle"] }, "site"

    get "/cp/utilities/health"
    assert_equal 1, props["system"]["entries"]

    post "/cp/utilities/rebuild_search"
    assert_redirected_to "/cp/utilities/search"
  end

  test "the utilities index lists every utility, and each one opens" do
    get "/cp/utilities"
    urls = props["utilities"].map { |utility| utility["url"] }

    assert_equal Nibble::Cp::Utilities::LIST.size, urls.size
    urls.each do |url|
      get url
      assert_response :success, "#{url} is listed but doesn't open"
    end
  end

  test "every link the sidebar hands out opens" do
    create_entry("articles", { "title" => "Something to list" })
    urls = Nibble::Cp::Navigation.for(users(:editor)).flat_map { |section| section["items"] }
      .flat_map { |item| [ item["url"], *Array(item["children"]).map { |child| child["url"] } ] }

    urls.each do |url|
      get url
      assert_response :success, "#{url} is in the menu but doesn't open"
    end
  end

  test "every link an index screen hands out opens its editor" do
    get "/cp/globals"
    get props["sets"].first["url"]
    assert_equal "cp/globals/Edit", component

    get "/cp/navigation"
    get props["menus"].first["url"]
    assert_equal "cp/navigation/Edit", component

    get "/cp/blueprints"
    get "/cp/blueprints/#{props['rows'].first['handle']}"
    assert_equal "cp/blueprints/Show", component, "blueprint handles contain a dot, which routing must not read as a format"
  end

  test "a cache tag is purged on its own, and the audit log is readable" do
    entry = create_entry("articles", { "title" => "Audited" })

    get "/cp/utilities/audit"
    row = props["audit"].find { |item| item["action"] == "record.created" }

    assert row, "the log is what makes a change traceable"
    assert_includes row["changed"], "Title", "an entry with no changed fields tells no one anything"

    post "/cp/utilities/purge_cache", params: { tags: "entry:#{entry.id}, collection:articles" }
    assert_redirected_to "/cp/utilities/cache"
    assert_equal "Cleared pages tagged entry:#{entry.id} and collection:articles.", flash[:notice]

    post "/cp/utilities/purge_cache", params: { tags: "  " }
    assert_equal "Name at least one cache tag.", flash[:alert], "clearing everything by accident is the failure to avoid"
  end

  test "authors can't reach tools they have no ability for" do
    sign_in_as users(:author)

    get "/cp/globals"
    assert_response :forbidden
    get "/cp/redirects"
    assert_response :forbidden
    get "/cp/utilities"
    assert_response :forbidden
  end
end
