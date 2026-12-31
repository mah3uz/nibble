require "test_helper"

class Nibble::LibraryTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  setup { use_library }

  def page(*blocks, body: nil, publish: true)
    entry = create_entry("landing", { "title" => "Page #{SecureRandom.hex(3)}", "blocks" => blocks, "body" => body }.compact)
    publish ? publish_entry(entry) : entry
  end

  def shared(block, **own) = { "type" => block.set_handle, "shared" => block.id.to_s }.merge(own.stringify_keys)
  def shown(entry, **options) = Nibble::Presenter.present([ entry.reload ], **options).first

  test "a shared block reaches the page with the props the block would have of its own" do
    block = share_block("quote", { words: "Superb" })
    entry = page(shared(block, anchor: "praise"), { "type" => "quote", "words" => "Superb", "anchor" => "praise" })

    first, second = shown(entry)["blocks"]
    assert_equal block.id.to_s, first["shared"]
    assert_equal second.except("id"), first.except("id", "shared")
  end

  test "the page keeps only the reference and its own fields, whatever is posted with it" do
    block = share_block("quote", { words: "Superb" })
    row = page(shared(block, anchor: "here", words: "Stale copy")).data["blocks"].first

    assert_equal %w[anchor id shared type], row.keys.sort
  end

  test "changing a shared block changes every page once it is published, and not while it is a draft" do
    block = share_block("quote", { words: "Superb" })
    pages = [ page(shared(block)), page(shared(block)) ]
    assert lifecycle(block, :save, "words" => "Better").ok?
    assert_equal %w[Superb Superb], pages.map { |entry| shown(entry)["blocks"].first["words"] }

    assert lifecycle(block.reload, :publish).ok?
    assert_equal %w[Better Better], pages.map { |entry| shown(entry)["blocks"].first["words"] }
  end

  test "a page leaves out a block that isn't published, in the trash or of another kind" do
    drafted = share_block("quote", { words: "Soon" }, publish: false)
    trashed = share_block("quote", { words: "Gone" })
    other = share_block("columns")
    entry = page(shared(drafted), shared(trashed), { "type" => "quote", "shared" => other.id.to_s }, { "type" => "plain", "body" => "Stays" })
    assert lifecycle(trashed, :trash, "force" => true).ok?

    assert_equal [ "Stays" ], shown(entry)["blocks"].pluck("body")
  end

  test "a page holding a block that was deleted can still be saved" do
    block = share_block("quote", { words: "Gone" })
    entry = page(shared(block))
    lifecycle(block, :trash, "force" => true)
    lifecycle(block, :purge)

    assert lifecycle(entry.reload, :save, "title" => "Renamed").ok?
  end

  test "what a shared block links to is resolved on the page, and published with it" do
    article = publish_entry(create_entry("articles", { "title" => "Case study" }))
    block = share_block("quote", { words: "See", article: [ article.id.to_s ] })
    _, tags = Nibble::Dependencies.track { @block = shown(page(shared(block)))["blocks"].first }

    assert_equal "Case study", @block["article"]["title"]
    assert_includes tags, "block:#{block.id}"
    assert_includes tags, "entry:#{article.id}"
  end

  test "publishing a shared block clears the pages that show it, even one that was waiting for it" do
    block = share_block("quote", { words: "Soon" }, publish: false)
    entry = page(shared(block))
    _, tags = Nibble::Dependencies.track { shown(entry) }
    assert_includes tags, "block:#{block.id}"

    purged = []
    cache = Nibble::PageCache.singleton_class
    original = Nibble::PageCache.method(:purge)
    cache.define_method(:purge) { |*list| purged.concat(list.flatten) }
    lifecycle(block, :publish)
    Nibble::Events.dispatch_pending
    assert_includes purged, "block:#{block.id}"
  ensure
    cache.define_method(:purge, original)
  end

  test "a page is found by the words of its shared block, and by the new ones after it changes" do
    block = share_block("quote", { words: "marzipan" })
    page(shared(block))
    Nibble::Events.dispatch_pending
    assert_equal 1, Nibble::Search.search("site", "marzipan", locale: "en").total

    lifecycle(block, :publish, "words" => "nougat")
    Nibble::Events.dispatch_pending
    assert_equal [ 0, 1 ], %w[marzipan nougat].map { |word| Nibble::Search.search("site", word, locale: "en").total }
  end

  test "rich text holds shared blocks too" do
    block = share_block("quote", { words: "Superb" })
    body = [ { "type" => "set", "attrs" => { "id" => "a", "values" => shared(block, anchor: "x") } } ]

    assert_equal [ [ "Superb", "x" ] ], shown(page(body:))["body"].map { |set| set.values_at("words", "anchor") }
  end

  test "trashing a block in use asks first and names where it is used" do
    block = share_block("quote", { words: "Superb" })
    entry = page(shared(block))
    result = lifecycle(block, :trash)

    assert result.needs_confirmation?
    assert_equal [ entry ], result.referrers.map(&:source)
  end

  test "a shared block can't hold another shared block" do
    quote = share_block("quote", { words: "Superb" })
    result = lifecycle(Nibble::Records::LibraryBlock.new(set_handle: "columns", locale: "en"), :create, "library_name" => "Two", "inner" => [ shared(quote) ])

    assert_match(/can't hold another shared block/, result.errors["base"].first)
  end

  test "two blocks of one name stay two, each with an address packages can name it by" do
    assert_equal %w[praise praise-2], [ share_block("quote", { words: "A" }), share_block("quote", { words: "B" }) ].map(&:slug)
  end

  test "a draft may be incomplete, and publishing asks for what is required" do
    block = share_block("quote", publish: false)
    assert_includes lifecycle(block, :publish).errors.keys, "words"
  end

  test "a set that asks for review keeps its blocks from going live without it" do
    use_library(workflow: "review")
    block = share_block("quote", { words: "Superb" }, publish: false)
    admin = users(:admin)
    assert_match(/needs approval/, lifecycle(block, :publish, actor: admin).errors["base"].first)

    %i[submit approve publish].each { |action| assert lifecycle(block, action, actor: admin).ok?, action.to_s }
    assert block.live?
  end

  test "each step asks for its own permission" do
    block = share_block("quote", { words: "Superb" })
    role = users(:author).roles.first
    try = ->(abilities, action) { role.update!(abilities:) && !lifecycle(block.reload, action, actor: users(:author).reload).forbidden? }

    assert_not try.(%w[library.view], :save)
    assert try.(%w[library.edit], :save)
    assert_not try.(%w[library.edit], :publish)
    assert try.(%w[library.publish], :publish)
    assert_not try.(%w[library.publish library.edit], :trash)
  end

  test "a set that leaves the library keeps its blocks out of the way rather than breaking what lists them" do
    block = share_block("quote", { words: "Superb" })
    entry = page(shared(block))
    path = @nibble_themes.join("records", "schema", "blueprints/collections/landing/page.yml")
    path.write(path.read.gsub("library: true", "library: false"))
    Nibble.reset_schema!

    assert_empty shown(entry)["blocks"]
    assert_empty block.reload.blueprint_fields.handles
  end

  test "a package carries the library, and importing it elsewhere puts the same blocks on the same pages" do
    article = publish_entry(create_entry("articles", { "title" => "Case study" }))
    block = share_block("quote", { words: "Superb", article: [ article.id.to_s ] })
    share_block("quote", { words: "Unfinished" }, publish: false, name: "Later")
    entry = page(shared(block, anchor: "praise"))
    body = page(body: [ { "type" => "set", "attrs" => { "id" => "a", "values" => shared(block) } } ])
    dir = Pathname(Dir.mktmpdir("library-package"))
    files = Nibble::Packages::Exporter.new(dir).call
    before = [ entry, body ].map { |record| shown(record).slice("title", "blocks", "body").to_json.gsub(/"(id|shared|srcset)":"?[^",}]*"?/, "") }
    assert_includes files, "library/quote/en/praise.yml"

    Nibble::Records::Entry.delete_all
    Nibble::Records::LibraryBlock.delete_all
    2.times { |run| Nibble::Packages::Importer.new(dir, mode: "update").call.then { |report| assert report.ok?, report.errors.join("\n"); assert_empty report.created + report.updated if run == 1 } }

    imported = [ entry, body ].map { |record| Nibble::Records::Entry.find_by!(slug: record.slug) }
    assert_equal before, imported.map { |record| shown(record).slice("title", "blocks", "body").to_json.gsub(/"(id|shared|srcset)":"?[^",}]*"?/, "") }
    assert_equal({ "later" => "draft", "praise" => "published" }, Nibble::Records::LibraryBlock.pluck(:slug, :status).to_h)
  end

  test "a package naming a shared block nobody has is refused before anything is written" do
    dir = Pathname(Dir.mktmpdir("library-package"))
    dir.join("collections/landing/en").mkpath
    dir.join("collections/landing/en/home.yml").write({ "title" => "Home", "blocks" => [ { "type" => "quote", "shared" => "quote/nobody" } ] }.to_yaml)

    assert_match "unknown shared block 'quote/nobody'", Nibble::Packages::Importer.new(dir).call.errors.join
    assert_not Nibble::Records::Entry.exists?(slug: "home")
  end

  test "a set's picture comes from the theme or the site, and never from anywhere else on the server" do
    picture = Nibble.config.theme_path.join("previews/cta.svg").tap { |file| file.dirname.mkpath }
    picture.write("<svg/>")
    outside = Nibble.config.theme_path.join("../outside.svg").cleanpath.tap { |file| file.write("<svg/>") }
    assert_match %r{\A/cp/set-previews/previews/cta.svg\?v=\d+\z}, Nibble::SetPreviews.url("previews/cta.svg")
    [ "previews/missing.png", "theme.yml", "../outside.svg", outside.to_s, nil, [ "a.png" ] ].each do |path|
      assert_nil Nibble::SetPreviews.url(path), path.inspect
    end
  end

  test "the check catches a shared set that can't work" do
    use_library(quote: { library: { workflow: "strict" }, own: %w[missing], fields: [ { handle: "shared", field: { type: "text" } } ] })
    messages = Nibble::Library.problems(Nibble.schema).map(&:last).join("\n")

    assert_match "library must be true, false or { workflow: simple or review }", messages
    assert_match "own names 'missing'", messages
    assert_match "'shared' is reserved", messages
    assert_match "a shared block has one shape", messages
  end

  test "an app reads and changes shared blocks through its own operations, and can place one on a page" do
    Nibble::AgentAccess.update!(enabled: true)
    caller = Nibble::Operations::Caller.new(principal: Nibble::Principal.for(users(:admin)), site: "https://example.com", ip: nil)
    call = ->(name, input) { Nibble::Operations.call(name, input, caller:) }
    created = call.("create_library_block", { "set" => "quote", "data" => { "library_name" => "Praise", "words" => "Superb" } })
    assert_equal "draft", created["status"]
    call.("transition_library_block", { "id" => created["id"], "action" => "publish" })
    entry = call.("create_entry", { "collection" => "landing", "data" => { "title" => "Home", "blocks" => [ { "type" => "quote", "shared" => created["id"].to_s } ] } })

    assert_equal "Superb", shown(Nibble::Records::Entry.find(entry["id"]))["blocks"].first["words"]
    assert_equal [ 1 ], call.("list_library", {})["blocks"].pluck("used_by")
    rows = call.("describe_schema", { "kind" => "collection", "handle" => "landing" })["blueprints"].first["fields"].find { |field| field["handle"] == "blocks" }
    assert_includes rows.dig("schema", "items", "oneOf").pluck("required"), %w[type shared]
  end
end
