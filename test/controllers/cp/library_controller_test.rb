require "test_helper"

class Nibble::Cp::LibraryControllerTest < ActionDispatch::IntegrationTest
  include NibbleRecordsHelper

  setup do
    use_library
    sign_in_as users(:admin)
  end

  def props = inertia.props.deep_stringify_keys
  def inertia_get(path) = get(path, headers: { "X-Inertia" => "true", "X-Inertia-Version" => InertiaRails.configuration.version.to_s }).then { response.parsed_body["props"] }

  def limit_to(*abilities)
    users(:author).roles.each { |role| role.update!(abilities:) }
    sign_in_as users(:author)
  end

  def page_with(block) = publish_entry(create_entry("landing", { "title" => "Home", "blocks" => [ { "type" => block.set_handle, "shared" => block.id.to_s } ] }))

  test "one list holds every kind, says where each is used, and narrows to one kind" do
    quote = share_block("quote", { words: "Superb" })
    share_block("columns", name: "Three up")
    page_with(quote)

    rows = inertia_get("/cp/library").dig("listing", "rows")
    assert_equal [ [ "Praise", "Quote", 1 ], [ "Three up", "Columns", 0 ] ], rows.map { |row| row.values_at("title", "set_handle", "used_by") }
    assert_equal [ "Three up" ], inertia_get("/cp/library?kind=columns").dig("listing", "rows").pluck("title")
  end

  test "a page's block goes to the library live, so the page can point at it straight away" do
    post "/cp/library/share", params: { set: "quote", name: "Praise", values: { words: "Superb", anchor: "top" } }, as: :json

    assert_response :created
    block = Nibble::Records::LibraryBlock.find(response.parsed_body.dig("data", "id"))
    assert block.live?
    assert_equal({ "words" => "Superb" }, block.data, "the page's own fields stay with the page")
  end

  test "someone who can't publish saves a draft, and the answer says it isn't live" do
    limit_to("library.view", "library.edit")
    post "/cp/library/share", params: { set: "quote", name: "Praise", values: { words: "Superb" } }, as: :json

    assert_equal [ "draft", false ], response.parsed_body["data"].values_at("status", "live")
  end

  test "an incomplete block isn't half saved" do
    post "/cp/library/share", params: { set: "quote", name: "Praise", values: {} }, as: :json

    assert_response :unprocessable_entity
    assert response.parsed_body["errors"].key?("words")
    assert_equal 0, Nibble::Records::LibraryBlock.count
  end

  test "a copy holds what pages show now, not a draft waiting to be published" do
    block = share_block("quote", { words: "Superb" })
    lifecycle(block, :save, "words" => "Unfinished")
    get "/cp/library/#{block.id}/content"

    assert_equal "Superb", response.parsed_body.dig("values", "words")
    assert_not response.parsed_body["values"].key?("library_name")
  end

  test "the picker offers the kinds the field allows, in the page's language" do
    quote = share_block("quote", { words: "Superb" })
    share_block("columns", name: "Three up")
    get "/cp/library/options", params: { sets: [ "quote" ], locale: "en" }
    assert_equal [ [ quote.id.to_s, "Superb" ] ], response.parsed_body["data"].map { |item| item.values_at("id", "preview") }

    get "/cp/library/options", params: { sets: [ "quote" ], locale: "fr" }
    assert_empty response.parsed_body["data"]
  end

  test "deleting one in use needs the person to have been told" do
    block = share_block("quote", { words: "Superb" })
    page_with(block)
    post "/cp/library/#{block.id}/trash"
    assert_not block.reload.trashed?

    post "/cp/library/#{block.id}/trash", params: { block: { force: true } }, as: :json
    assert block.reload.trashed?
  end

  test "saving, publishing and restoring an earlier version work as they do for an entry" do
    block = share_block("quote", { words: "Superb" })
    patch "/cp/library/#{block.id}", params: { block: { words: "Better", lock_version: block.lock_version } }
    assert_redirected_to "/cp/library/#{block.id}/edit"
    assert_equal [ "Superb", "Better" ], [ block.reload.data["words"], block.draft.data["words"] ]
    post "/cp/library/#{block.id}/publish"
    assert_equal "Better", block.reload.data["words"]

    get "/cp/library/#{block.id}/revisions"
    earlier = response.parsed_body["versions"].find { |version| version.dig("changes", "words", "to") == "Superb" }["id"]
    post "/cp/library/#{block.id}/revisions/#{earlier}/restore", params: { lock_version: block.lock_version }
    assert_equal "Superb", block.reload.draft.data["words"]
  end

  test "each part of the library asks for its own permission" do
    block = share_block("quote", { words: "Superb" })
    limit_to("entries.landing.*")
    [ "/cp/library", "/cp/library/options", "/cp/library/#{block.id}/edit", "/cp/library/#{block.id}/content", "/cp/library/#{block.id}/revisions" ].each do |path|
      get path
      assert_response :forbidden, path
    end
    assert_nil inertia_get("/cp")["cp"]["nav"].flat_map { |section| section["items"] }.find { |item| item["url"] == "/cp/library" }

    limit_to("library.view")
    patch "/cp/library/#{block.id}", params: { block: { words: "Mine" } }
    assert_response :forbidden
  end

  test "several are published, unpublished or trashed at once" do
    blocks = [ share_block("quote", { words: "A" }), share_block("quote", { words: "B" }) ]
    post "/cp/actions", params: { resource: "library", handle: "unpublish", ids: blocks.map(&:id) }

    assert_equal %w[unpublished unpublished], blocks.map { |block| block.reload.status }
  end

  test "the page's form says what each shared block is" do
    block = share_block("quote", { words: "Superb" })
    page = page_with(block)
    summary = inertia_get("/cp/collections/landing/entries/#{page.id}/edit").dig("field_meta", "blocks", "shared", block.id.to_s)

    assert_equal [ "Praise", true, 1 ], summary.values_at("title", "live", "used_by")
  end

  test "a preview shows a shared block that was only just placed" do
    block = share_block("quote", { words: "Superb" })
    page = publish_entry(create_entry("landing", { "title" => "Home" }))
    preview = page.dup.tap { |copy| copy.id = page.id; copy.data = page.data.merge("blocks" => [ { "id" => "a", "type" => "quote", "shared" => block.id.to_s } ]) }

    assert_equal "Superb", Nibble::Presenter.present([ preview ]).first["blocks"].first["words"]
  end

  test "a set's picture is served to people signed in, and no other file is" do
    Nibble.config.theme_path.join("previews").mkpath
    Nibble.config.theme_path.join("previews/quote.svg").write("<svg/>")
    get "/cp/set-previews/previews/quote.svg"
    assert_equal [ "image/svg+xml", "<svg/>" ], [ response.media_type, response.body ]
    assert_match "default-src 'none'", response.headers["Content-Security-Policy"]

    Nibble.config.theme_path.join("../outside.svg").write("<svg/>")
    %w[theme.yml previews/%2e%2e/%2e%2e/outside.svg ..%2foutside.svg].each do |path|
      get "/cp/set-previews/#{path}"
      assert_response :not_found, path
    end

    sign_out
    get "/cp/set-previews/previews/quote.svg"
    assert_response :redirect
  end

  test "saving a block to the library offers the shared one to other pages with the same block, live ones included" do
    copy = { "type" => "quote", "words" => "Superb" }
    here, there = %w[Here There].map { |title| publish_entry(create_entry("landing", { "title" => title, "blocks" => [ copy.merge("anchor" => title.downcase) ] })) }

    post "/cp/library/share", params: { set: "quote", name: "Praise", locale: "en", page: "entry:#{here.id}", values: { words: "Superb" } }, as: :json
    assert_equal 1, response.parsed_body["copies"], "the page being edited isn't another page"

    id = response.parsed_body.dig("data", "id")
    post "/cp/library/#{id}/copies", params: { page: "entry:#{here.id}" }, as: :json

    assert_equal({ "changed" => 1, "failures" => [] }, response.parsed_body)
    assert_equal({ "type" => "quote", "anchor" => "there", "shared" => id }, there.reload.data["blocks"].first.except("id"))
    assert there.live?
    assert_nil there.draft, "nothing waits to be published, since the page shows what it showed"
    assert_equal "Superb", here.reload.data.dig("blocks", 0, "words")
  end

  test "someone who can't publish pages isn't offered to change live ones" do
    2.times { |index| publish_entry(create_entry("landing", { "title" => "Page #{index}", "blocks" => [ { "type" => "quote", "words" => "Superb" } ] })) }
    limit_to("library.*", "entries.landing.edit")

    post "/cp/library/share", params: { set: "quote", name: "Praise", locale: "en", values: { words: "Superb" } }, as: :json

    assert_equal 0, response.parsed_body["copies"]
  end
end
