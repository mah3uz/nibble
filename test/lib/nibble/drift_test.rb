require "test_helper"

class Nibble::DriftTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  def issues = Nibble::Drift.issues.map { |issue| "#{issue.source}: #{issue.message}" }

  def migration(name, *operations)
    path = @nibble_themes.join("records/schema/migrations/#{name}.yml")
    path.dirname.mkpath
    path.write({ "operations" => operations }.to_yaml)
  end

  def strand(entry, values) = entry.tap { entry.update_columns(data: entry.data.merge(values)) }

  def serve_from_files(handle)
    path = @nibble_themes.join("records/schema/collections/#{handle}.yml")
    path.write(YAML.safe_load(path.read).merge("files" => handle).to_yaml)
    Nibble.reset_schema!
  end

  # No operation empties a collection the schema still has, so reporting one served from files asks for a
  # migration that cannot be written — and the rows it is measuring are read by nothing.
  test "a collection served from files is not measured against the rows it left behind" do
    2.times { |index| strand(create_entry("articles", { "title" => "A#{index}" }), "intro" => "Old") }

    assert_not_empty issues, "as rows, a removed field they still hold is real drift"

    serve_from_files("articles")

    assert_empty issues
  end

  test "a field the schema no longer has, with data still in it, is reported with how much" do
    2.times { |index| strand(create_entry("articles", { "title" => "A#{index}" }), "intro" => "Old") }

    assert_equal [ "collections/articles: intro was removed and 2 records still hold it; #{Nibble::Drift::HINT}" ], issues
  end

  # An entry keeps a sidebar taxonomy and the search toggle outside its blueprint; they were never removed.
  test "fields an entry gains beside its blueprint are not reported as removed" do
    @nibble_themes.join("site_schema").mkpath
    @nibble_themes.join("site_schema/search.yml").write({ "schema" => 1, "indexes" => { "site" => { "collections" => [ "docs" ] } } }.to_yaml)
    Nibble.reset_schema!
    strand(create_entry("docs", { "title" => "Guide", "body" => "Body" }), "tags" => [ create_term("Pricing").id.to_s ], "search" => false)

    assert_empty issues
  end

  test "a removed field nobody filled in is no loss, so it isn't reported" do
    strand(create_entry("articles", { "title" => "A" }), "intro" => nil)

    assert_empty issues
  end

  test "a field someone cleared holds nothing, so removing it afterwards strands nothing" do
    article = create_entry("articles", { "title" => "A", "summary" => "Old" })
    lifecycle(article, :save, "summary" => "")

    assert_not article.reload.data.key?("summary")
  end

  test "a pending migration that moves the data covers it" do
    strand(create_entry("articles", { "title" => "A" }), "intro" => "Old")
    migration("2026_10_01_rename", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })

    assert_empty issues
  end

  test "a pending migration that moves or removes the field covers it, and only that field" do
    strand(create_entry("articles", { "title" => "A" }), "intro" => "Old", "legacy" => "Old")
    migration("2026_10_01_move", { "move_field" => { "from" => { "collection" => "articles", "field" => "intro" },
                                                     "to" => { "collection" => "articles", "field" => "summary" } } })

    assert_equal [ "collections/articles: legacy was removed and 1 record still hold it; #{Nibble::Drift::HINT}" ], issues

    migration("2026_10_02_remove", { "remove_field" => { "collection" => "articles", "field" => "legacy" } })
    assert_empty issues
  end

  test "a draft holding a removed field counts as stranded too" do
    article = publish_entry(create_entry("articles", { "title" => "Live" }))
    lifecycle(article.reload, :save, { "title" => "Edited" })
    article.draft.update_columns(data: article.draft.data.merge("intro" => "In a draft"))

    assert_equal [ "collections/articles: intro was removed and 1 record still hold it; #{Nibble::Drift::HINT}" ], issues
  end

  test "entries on a blueprint that was removed are reported, unless a migration moves them" do
    create_entry("articles", { "title" => "A" }).update_columns(blueprint: "landing")

    assert_match "blueprint 'landing' was removed and 1 record still use it", issues.sole

    migration("2026_10_01_move", { "change_blueprint" => { "collection" => "articles", "from" => "landing", "to" => "article" } })
    assert_empty issues
  end

  test "records in a collection the schema dropped are reported" do
    create_entry("articles", { "title" => "A" }).update_columns(collection: "news")

    assert_equal [ "collections/news: collection 'news' was removed and 1 record still belong to it; add a rename_collection or delete_collection migration in site/schema/migrations" ], issues
  end

  # An upgrade checks for drift before it runs content migrations and refuses to boot on what it finds. A
  # migration written to empty the collection is the answer to this issue, so reporting it anyway makes the
  # only remedy unreachable: the site cannot start, and starting is what would have applied the fix.
  test "a collection the schema dropped is not reported when a migration is pending to empty it" do
    create_entry("articles", { "title" => "A" }).update_columns(collection: "news")

    migration("2026_10_02_drop", { "delete_collection" => { "collection" => "news" } })
    assert_empty issues
  end

  test "a collection the schema dropped is not reported when a migration is pending to rename it" do
    create_entry("articles", { "title" => "A" }).update_columns(collection: "news")

    migration("2026_10_02_rename", { "rename_collection" => { "from" => "news", "to" => "articles" } })
    assert_empty issues
  end

  # A migration for some other collection says nothing about this one.
  test "a collection the schema dropped is still reported when the pending migration is for another" do
    create_entry("articles", { "title" => "A" }).update_columns(collection: "news")

    migration("2026_10_02_other", { "delete_collection" => { "collection" => "bulletins" } })
    assert_equal [ "collections/news: collection 'news' was removed and 1 record still belong to it; add a rename_collection or delete_collection migration in site/schema/migrations" ], issues
  end

  test "a global set the schema dropped is reported with the migrations that clear it, until one is pending" do
    Nibble::Records::GlobalSet.create!(handle: "site", locale: "en", data: {}).update_columns(handle: "contact")

    assert_equal [ "globals/contact: global set 'contact' was removed and 1 record still belong to it; add a rename_global or delete_global migration in site/schema/migrations" ], issues

    migration("2026_10_02_drop", { "delete_global" => { "global" => "contact" } })
    assert_empty issues
  end

  test "a field whose type changed while holding data is caught against the last snapshot" do
    create_entry("articles", { "title" => "A", "summary" => "Some text" })
    assert_empty issues, "no snapshot yet, so nothing to compare types with"

    Nibble::Drift.record_snapshot!
    snapshot = Nibble::Records::SchemaSnapshot.latest
    snapshot.update_columns(types: snapshot.types.deep_merge("collections/articles" => { "summary" => "toggle" }))

    assert_equal [ "collections/articles: summary changed from toggle to textarea and 1 record hold a value; #{Nibble::Drift::HINT}" ], issues
  end

  test "a snapshot is only written when the types actually changed" do
    assert Nibble::Drift.record_snapshot!
    assert_not Nibble::Drift.record_snapshot!
    assert_equal 1, Nibble::Records::SchemaSnapshot.count
  end

  test "nibble:check fails on stranded data, and --allow-data-loss turns it into a warning" do
    strand(create_entry("articles", { "title" => "A" }), "intro" => "Old")

    blocked = Nibble::Check.run
    assert_not blocked.ok?
    assert(blocked.problems.any? { |problem| problem.message.include?("intro was removed") })

    allowed = Nibble::Check.run(allow_data_loss: true)
    assert(allowed.warnings.any? { |warning| warning.message.include?("intro was removed") })
    assert(allowed.problems.none? { |problem| problem.message.include?("intro was removed") })
  end

  test "a removed taxonomy names the migrations that answer it in full" do
    create_term("Pricing")
    replace_taxonomy("tags")

    assert_includes issues, "taxonomies/tags: taxonomy 'tags' was removed and 1 record still belong to it; add a rename_taxonomy or delete_taxonomy migration in site/schema/migrations"
  end
end
