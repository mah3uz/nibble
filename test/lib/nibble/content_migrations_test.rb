require "test_helper"

class Nibble::ContentMigrationsTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  def migration(name, *operations)
    path = @nibble_themes.join("records/schema/migrations/#{name}.yml")
    path.dirname.mkpath
    path.write({ "operations" => operations }.to_yaml)
  end

  def legacy(entry, values)
    entry.update_columns(data: entry.data.merge(values))
    entry
  end

  def global_schema(handle, fields)
    @nibble_themes.join("records/schema/globals").mkpath
    @nibble_themes.join("records/schema/globals/#{handle}.yml").write({ "title" => handle.capitalize, "blueprint" => { "title" => handle.capitalize,
      "tabs" => { "main" => { "sections" => [ { "fields" => fields.map { |field, type| { "handle" => field, "field" => { "type" => type } } } } ] } } } }.to_yaml)
    Nibble.reset_schema!
  end

  def save_global(handle, locale, values)
    record = Nibble::Records::GlobalSet.find_or_initialize_by(handle:, locale:)
    assert lifecycle(record, :save, values).ok?
    record.reload
  end

  def in_two_locales
    Nibble.config = Nibble::Config.new({ "theme" => "records", "url" => "https://example.com", "reserved_paths" => [ "/cp" ],
                                         "locales" => [ { "code" => "en", "default" => true }, { "code" => "fr", "url_prefix" => "/fr" } ] },
      themes_path: @nibble_themes, site_schema_path: @nibble_themes.join("site_schema"), agents_path: @nibble_themes.join("agents"))
    Nibble.reset_schema!
    yield
  end

  def run_migrations(dry_run: false)
    results = Nibble::ContentMigrations.run(dry_run:)
    Nibble::Events.dispatch_pending
    results
  end

  test "a renamed field takes its data with it, so nothing looks lost after the schema changes" do
    article = legacy(create_entry("articles", { "title" => "One" }), "intro" => "Old text")
    migration("2026_10_01_rename_intro", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })

    results = run_migrations

    assert_equal "Old text", article.reload.data["summary"]
    assert_not article.data.key?("intro")
    assert_equal [ [ "rename articles.intro to summary", 1 ] ], results.first.counts
    assert_equal "import", article.revisions.last.kind
  end

  test "a pending draft is migrated too, so publishing it later can't bring the old field back" do
    article = publish_entry(create_entry("articles", { "title" => "Live" }))
    lifecycle(article.reload, :save, { "title" => "Edited" })
    article.draft.update_columns(data: article.draft.data.merge("intro" => "Draft text"))
    migration("2026_10_01_rename_intro", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })

    run_migrations

    assert_equal "Draft text", article.reload.draft.data["summary"]
    assert_not article.draft.data.key?("intro")
  end

  test "a rename never overwrites a value already in the new field" do
    article = legacy(create_entry("articles", { "title" => "One", "summary" => "Kept" }), "intro" => "Old")
    migration("2026_10_01_rename_intro", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })

    run_migrations

    assert_equal "Kept", article.reload.data["summary"]
  end

  test "a migration runs once, however many times the task does" do
    legacy(create_entry("articles", { "title" => "One" }), "intro" => "Old")
    migration("2026_10_01_rename_intro", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })

    run_migrations
    revisions = Nibble::Records::Revision.count

    assert_empty run_migrations
    assert_equal revisions, Nibble::Records::Revision.count
  end

  test "a default fills only the entries that have no value" do
    blank = create_entry("articles", { "title" => "Blank" })
    set = create_entry("articles", { "title" => "Set", "summary" => "Mine" })
    migration("2026_10_02_default_summary", { "set_default" => { "collection" => "articles", "field" => "summary", "value" => "None yet" } })

    results = run_migrations

    assert_equal [ "None yet", "Mine" ], [ blank.reload.data["summary"], set.reload.data["summary"] ]
    assert_equal 1, results.first.counts.first.last
  end

  test "a plain text field becomes real taxonomy terms, reusing the ones that exist" do
    existing = create_term("Design")
    first = legacy(create_entry("articles", { "title" => "One" }), "category_name" => "Design")
    second = legacy(create_entry("articles", { "title" => "Two" }), "category_name" => [ "Design", "Colour" ])
    migration("2026_10_03_categories", { "move_to_taxonomy" => { "collection" => "articles", "field" => "category_name", "taxonomy" => "tags" } })

    run_migrations

    colour = Nibble::Records::Term.find_by!(taxonomy: "tags", slug: "colour")
    assert_equal [ existing.id.to_s ], first.reload.data["tags"]
    assert_equal [ existing.id.to_s, colour.id.to_s ], second.reload.data["tags"]
    assert_not second.data.key?("category_name")
    assert_equal 2, Nibble::Records::Term.where(taxonomy: "tags").count, "Design wasn't created twice"
    assert Nibble::Records::Relation.exists?(source_id: second.id, target_type: "term", target_id: colour.id), "relations follow"
  end

  test "entries can be moved to another blueprint" do
    theme = @nibble_themes.join("records/schema")
    theme.join("blueprints/collections/articles/feature.yml").write({ "title" => "Feature", "tabs" => { "main" => { "sections" => [
      { "fields" => [ { "handle" => "title", "field" => { "type" => "text" } } ] } ] } } }.to_yaml)
    collection = YAML.safe_load_file(theme.join("collections/articles.yml"))
    theme.join("collections/articles.yml").write(collection.merge("blueprints" => %w[article feature]).to_yaml)
    Nibble.reset_schema!
    article = create_entry("articles", { "title" => "One" })
    migration("2026_10_04_features", { "change_blueprint" => { "collection" => "articles", "from" => "article", "to" => "feature" } })

    run_migrations

    assert_equal "feature", article.reload.blueprint
  end

  test "a dry run counts what would change and changes nothing" do
    article = legacy(create_entry("articles", { "title" => "One" }), "intro" => "Old")
    migration("2026_10_01_rename_intro", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })

    results = run_migrations(dry_run: true)

    assert_equal 1, results.first.counts.first.last
    assert_equal "Old", article.reload.data["intro"]
    assert_equal 0, Nibble::Records::ContentMigration.count, "a dry run isn't recorded as run"
  end

  test "one bad migration stops the lot before anything is written" do
    article = legacy(create_entry("articles", { "title" => "One" }), "intro" => "Old")
    migration("2026_10_01_rename_intro", { "rename_field" => { "collection" => "articles", "from" => "intro", "to" => "summary" } })
    migration("2026_10_02_broken", { "rename_field" => { "collection" => "nowhere", "from" => "a", "to" => "b" } })

    error = assert_raises(Nibble::Error) { run_migrations }

    assert_match "2026_10_02_broken.yml: operations.0", error.message
    assert_equal "Old", article.reload.data["intro"]
  end

  test "a removed collection's records can be cleared, which nibble:check otherwise reports with nothing to run" do
    doc = create_entry("docs", { "title" => "Stranded" })
    kept = create_entry("articles", { "title" => "Still here" })
    Nibble::Revisions.write(doc, :import, snapshot: doc.snapshot, actor: nil, message: "before")
    Nibble::Records::Draft.create!(record: doc, data: { "title" => "Unpublished" })
    Nibble::Records::Relation.create!(source: doc, target_type: "asset", target_id: 1, field: "image", locale: "en")
    Nibble::Records::Relation.create!(source: kept, target_type: "entry", target_id: doc.id, field: "related", locale: "en")
    role = Nibble::Role.create!(handle: "specific", title: "Specific", abilities: %w[entries.docs.edit entries.*.view])
    @nibble_themes.join("records/schema/collections/docs.yml").delete
    FileUtils.rm_rf(@nibble_themes.join("records/schema/blueprints/collections/docs"))
    Nibble.reset_schema!

    migration("2026_10_01_drop_docs", { "delete_collection" => { "collection" => "docs" } })
    run_migrations

    assert_empty Nibble::Records::Entry.where(collection: "docs")
    assert_empty Nibble::Records::Revision.where(record_type: "entry", record_id: doc.id)
    assert_empty Nibble::Records::Draft.where(record_type: "entry", record_id: doc.id)
    assert_empty Nibble::Records::Relation.where(source_type: "entry", source_id: doc.id)
    assert_empty Nibble::Records::Relation.where(target_type: "entry", target_id: doc.id),
                 "a relation left pointing at a deleted entry would resurface under a reused id"
    assert_equal "Still here", kept.reload.title, "only the removed collection's records go"
    assert_equal %w[entries.*.view], role.reload.abilities, "a collection given the handle later starts with nobody holding it"
  end

  # The handle is a column on every record, so a site that renames a collection in its schema strands all of
  # them; without this there is no way to bring them across, and the site refuses to boot.
  test "a renamed collection's records are carried over to the new handle" do
    doc = create_entry("docs", { "title" => "Carried" })
    kept = create_entry("articles", { "title" => "Still here" })
    uri = doc.uri
    @nibble_themes.join("records/schema/collections/docs.yml").delete
    FileUtils.rm_rf(@nibble_themes.join("records/schema/blueprints/collections/docs"))
    Nibble.reset_schema!

    migration("2026_10_01_rename_docs", { "rename_collection" => { "from" => "docs", "to" => "articles" } })
    run_migrations

    assert_empty Nibble::Records::Entry.where(collection: "docs")
    assert_equal "articles", doc.reload.collection
    assert_equal "Carried", doc.title, "a rename moves the handle and nothing else"
    assert_equal uri, doc.uri, "addresses come from the route, so a rename is not a move"
    assert_equal "articles", kept.reload.collection
  end

  test "a collection still in the schema is never renamed away from" do
    create_entry("articles", { "title" => "One" })
    migration("2026_10_01_rename_live", { "rename_collection" => { "from" => "articles", "to" => "docs" } })

    error = assert_raises(Nibble::Error) { run_migrations }

    assert_match "still in the schema", error.message
    assert_equal 1, Nibble::Records::Entry.where(collection: "articles").count
  end

  test "a rename to a collection the schema does not have is refused" do
    @nibble_themes.join("records/schema/collections/docs.yml").delete
    FileUtils.rm_rf(@nibble_themes.join("records/schema/blueprints/collections/docs"))
    Nibble.reset_schema!
    migration("2026_10_01_rename_nowhere", { "rename_collection" => { "from" => "docs", "to" => "nowhere" } })

    error = assert_raises(Nibble::Error) { run_migrations }

    assert_match "isn't in the schema", error.message
  end

  test "a collection still in the schema is never deleted by a migration" do
    create_entry("articles", { "title" => "One" })
    migration("2026_10_01_drop_articles", { "delete_collection" => { "collection" => "articles" } })

    error = assert_raises(Nibble::Error) { run_migrations }

    assert_match "still in the schema", error.message
    assert_equal 1, Nibble::Records::Entry.where(collection: "articles").count
  end

  test "a global's field is renamed in every locale, so no translation is stranded under the old name" do
    global_schema("contact", "phone" => "text", "telephone" => "text")
    in_two_locales do
      english = save_global("contact", "en", "phone" => "555 0100")
      french = save_global("contact", "fr", "phone" => "01 23 45")
      global_schema("contact", "telephone" => "text")
      migration("2026_10_05_rename_phone", { "rename_field" => { "global" => "contact", "from" => "phone", "to" => "telephone" } })

      assert_empty Nibble::Drift.issues, "the pending rename answers the removed field"

      results = run_migrations

      assert_equal [ [ "rename contact.phone to telephone", 2 ] ], results.first.counts
      assert_equal [ "555 0100", "01 23 45" ], [ english.reload.data["telephone"], french.reload.data["telephone"] ]
      assert_not english.data.key?("phone")
      assert_equal "import", english.revisions.last.kind
      assert_equal "555 0100", english.revisions.last.data["telephone"]
      assert_empty Nibble::Drift.issues
    end
  end

  test "a global's default fills only the locales where it is empty" do
    global_schema("contact", "phone" => "text", "hours" => "text")
    in_two_locales do
      blank = save_global("contact", "en", "phone" => "555 0100")
      set = save_global("contact", "fr", "hours" => "9–5")
      migration("2026_10_06_hours", { "set_default" => { "global" => "contact", "field" => "hours", "value" => "By appointment" } })

      results = run_migrations

      assert_equal [ "By appointment", "9–5" ], [ blank.reload.data["hours"], set.reload.data["hours"] ]
      assert_equal 1, results.first.counts.first.last
    end
  end

  def move_rating(name, **options)
    migration(name, { "move_field" => { "from" => { "global" => "listing", "field" => "google_rating" },
                                        "to" => { "global" => "social", "field" => "rating" } }.merge(options.stringify_keys) })
  end

  # Overwriting would destroy what an editor already put in the new place, with no revision of the global it came
  # from to say why; leaving it keeps both values and keeps nibble:check refusing until someone decides.
  test "a move never overwrites a value already in the destination, and reports the record it left" do
    global_schema("listing", "google_rating" => "integer", "name" => "text")
    global_schema("social", "rating" => "integer")
    in_two_locales do
      english = save_global("listing", "en", "google_rating" => 4)
      french = save_global("listing", "fr", "google_rating" => 5)
      kept = save_global("social", "en", "rating" => 3)
      global_schema("listing", "name" => "text")
      move_rating("2026_10_07_move_rating")

      results = run_migrations

      label, count = results.first.counts.sole
      assert_equal "move listing.google_rating to social.rating, leaving global #{english.id} (en) where rating already holds a value", label
      assert_equal 1, count
      assert_equal 3, kept.reload.data["rating"]
      assert_equal 4, english.reload.data["google_rating"], "the value it couldn't move stays where it was"
      assert_equal 5, Nibble::Records::GlobalSet.find_by!(handle: "social", locale: "fr").data["rating"], "a locale with no social set yet gets one"
      assert_not french.reload.data.key?("google_rating")
      assert_equal [ "globals/listing: google_rating was removed and 1 record still hold it; #{Nibble::Drift::HINT}" ],
                   Nibble::Drift.issues.map { |issue| "#{issue.source}: #{issue.message}" }

      move_rating("2026_10_08_overwrite_rating", overwrite: true)
      run_migrations

      assert_equal 4, kept.reload.data["rating"]
      assert_not english.reload.data.key?("google_rating")
      assert_equal 3, kept.revisions.reverse_order.second.data["rating"], "the value it replaced is still in the history"
      assert_empty Nibble::Drift.issues
    end
  end

  test "moving a value again changes nothing, so a repeated operation is harmless" do
    global_schema("listing", "google_rating" => "integer")
    global_schema("social", "rating" => "integer")
    save_global("listing", "en", "google_rating" => 4)
    move_rating("2026_10_07_move_rating")
    run_migrations
    revisions = Nibble::Records::Revision.count

    move_rating("2026_10_08_move_rating_again")
    results = run_migrations

    assert_equal 0, results.first.counts.sole.last
    assert_equal revisions, Nibble::Records::Revision.count
    assert_equal 4, Nibble::Records::GlobalSet.find_by!(handle: "social").data["rating"]
  end

  test "a dry run of a move counts it and moves nothing" do
    global_schema("listing", "google_rating" => "integer")
    global_schema("social", "rating" => "integer")
    listing = save_global("listing", "en", "google_rating" => 4)
    move_rating("2026_10_07_move_rating")

    results = run_migrations(dry_run: true)

    assert_equal [ [ "move listing.google_rating to social.rating", 1 ] ], results.first.counts
    assert_equal 4, listing.reload.data["google_rating"]
    assert_nil Nibble::Records::GlobalSet.find_by(handle: "social")
  end

  test "a value moves between the fields of one collection, in its draft too" do
    article = publish_entry(legacy(create_entry("articles", { "title" => "Live" }), "intro" => "Old"))
    lifecycle(article.reload, :save, { "title" => "Edited" })
    article.draft.update_columns(data: article.draft.data.merge("intro" => "Draft"))
    migration("2026_10_07_move_intro", { "move_field" => { "from" => { "collection" => "articles", "field" => "intro" },
                                                           "to" => { "collection" => "articles", "field" => "summary" } } })

    run_migrations

    assert_equal [ "Old", "Draft" ], [ article.reload.data["summary"], article.draft.data["summary"] ]
    assert_not article.data.key?("intro")
    assert_not article.draft.data.key?("intro")
  end

  test "a move is refused when its two ends couldn't hold the same value" do
    global_schema("listing", "google_rating" => "integer")
    global_schema("social", "rating" => "integer", "handle" => "text")
    Nibble::Drift.record_snapshot!
    global_schema("listing", {})
    refusals = {
      { "global" => "social", "field" => "handle" } => "listing.google_rating is integer and social.handle is text",
      { "global" => "social", "field" => "stars" } => "stars isn't a field of social",
      { "collection" => "articles", "field" => "summary" } => "moves between the fields of one collection or taxonomy, or between globals"
    }

    refusals.each_with_index do |(to, message), index|
      FileUtils.rm_rf(@nibble_themes.join("records/schema/migrations"))
      migration("2026_10_0#{index}_move", { "move_field" => { "from" => { "global" => "listing", "field" => "google_rating" }, "to" => to } })

      assert_match message, assert_raises(Nibble::Error) { run_migrations }.message
    end
  end

  test "a removed field's values are cleared from entries, drafts and globals, so nibble:check passes" do
    global_schema("listing", "google_rating" => "integer", "name" => "text")
    listing = save_global("listing", "en", "google_rating" => 4, "name" => "Cafe")
    article = publish_entry(legacy(create_entry("articles", { "title" => "Live" }), "intro" => "Old"))
    lifecycle(article.reload, :save, { "title" => "Edited" })
    article.draft.update_columns(data: article.draft.data.merge("intro" => "Draft"))
    global_schema("listing", "name" => "text")
    assert_equal 2, Nibble::Drift.issues.size

    migration("2026_10_07_remove", { "remove_field" => { "global" => "listing", "field" => "google_rating" } },
              { "remove_field" => { "collection" => "articles", "field" => "intro" } })
    results = run_migrations

    assert_equal [ [ "remove listing.google_rating", 1 ], [ "remove articles.intro", 1 ] ], results.first.counts
    assert_equal({ "name" => "Cafe" }, listing.reload.data)
    assert_not article.reload.data.key?("intro")
    assert_not article.draft.data.key?("intro")
    assert_equal [ 4, nil ], listing.revisions.last(2).map { |revision| revision.data["google_rating"] }, "the history keeps the value to restore"
    assert_equal "remove listing.google_rating", listing.revisions.last.message
    assert_empty Nibble::Drift.issues

    migration("2026_10_08_remove_again", { "remove_field" => { "global" => "listing", "field" => "google_rating" } })
    assert_equal 0, run_migrations.first.counts.sole.last
  end

  test "a field still in the schema is never removed by a migration" do
    article = create_entry("articles", { "title" => "One", "summary" => "Kept" })
    migration("2026_10_07_remove", { "remove_field" => { "collection" => "articles", "field" => "summary" } })

    error = assert_raises(Nibble::Error) { run_migrations }

    assert_match "summary is still a field of articles", error.message
    assert_equal "Kept", article.reload.data["summary"]
  end

  # A draft keeps an entry's columns beside its fields, so removing one by that name would empty the draft's status.
  test "a draft's columns are never removed as though they were fields" do
    migration("2026_10_07_remove", { "remove_field" => { "collection" => "articles", "field" => "status" } })

    assert_match "status isn't a field that can be removed", assert_raises(Nibble::Error) { run_migrations }.message
  end

  test "migrations run in date order across layers" do
    migration("2026_10_02_second", { "set_default" => { "collection" => "articles", "field" => "summary", "value" => "b" } })
    migration("2026_10_01_first", { "set_default" => { "collection" => "articles", "field" => "summary", "value" => "a" } })

    assert_equal %w[theme/2026_10_01_first theme/2026_10_02_second], Nibble::ContentMigrations.pending.map(&:name)
  end

  def move_schema(kind, from, to)
    folder = @nibble_themes.join("records/schema/#{kind}")
    folder.join("#{from}.yml").rename(folder.join("#{to}.yml"))
    blueprints = @nibble_themes.join("records/schema/blueprints/#{kind}/#{from}")
    blueprints.rename(blueprints.dirname.join(to)) if blueprints.exist?
    Nibble.reset_schema!
  end

  def drop_schema(kind, handle)
    @nibble_themes.join("records/schema/#{kind}/#{handle}.yml").delete
    FileUtils.rm_rf(@nibble_themes.join("records/schema/blueprints/#{kind}/#{handle}"))
    Nibble.reset_schema!
  end

  def save_menu(locale, tree)
    record = Nibble::Records::NavigationTree.find_or_initialize_by(handle: "docs_menu", locale:)
    assert lifecycle(record, :save, "tree" => tree).ok?
    record.reload
  end

  # One person holding the abilities through a role, and an app they connected with the same abilities granted.
  def delegate(*abilities)
    role = Nibble::Role.create!(handle: "specific", title: "Specific", abilities: abilities + %w[apps.connect])
    users(:author).roles = [ role ]
    Nibble::Grant.create!(user: users(:author), oauth_client: Nibble::OauthClient.cli, kind: "app", name: "Claude", preset: "custom", abilities:)
    Nibble::AgentAccess.update!(enabled: true, areas: { "navigation" => { "read" => true, "write" => true }, "globals" => { "read" => true, "write" => true } })
  end

  def person_and_app_can?(ability)
    user = Nibble::User.find(users(:author).id)
    grant = Nibble::Grant.find_by!(name: "Claude")
    [ nil, grant ].map { |held| Nibble::Policy.can?(Nibble::Principal.new(user:, grant: held), ability) }
  end

  def run_again
    Nibble::Records::ContentMigration.delete_all
    run_migrations
  end

  test "a renamed menu keeps every item in every locale, and whoever could edit it still can" do
    in_two_locales do
      doc = create_entry("docs", { "title" => "Guide" })
      english = save_menu("en", [ { "type" => "entry", "id" => doc.id, "children" => [ { "type" => "url", "title" => "Home", "url" => "/" } ] } ])
      french = save_menu("fr", [ { "type" => "url", "title" => "Accueil", "url" => "/fr" } ])
      delegate("navigation.docs_menu.edit")
      move_schema("navigation", "docs_menu", "guide_menu")
      migration("2026_10_30_rename_menu", { "rename_navigation" => { "from" => "docs_menu", "to" => "guide_menu" } })
      editor = roles(:editor).abilities

      results = run_migrations

      assert_equal [ [ "rename navigation docs_menu to guide_menu", 2 ] ], results.first.counts
      assert_empty Nibble::Records::NavigationTree.where(handle: "docs_menu")
      assert_equal [ "guide_menu", english.tree ], [ english.reload.handle, english.tree ]
      assert_equal [ "guide_menu", french.tree ], [ french.reload.handle, french.tree ]
      assert english.revisions.any?, "the id is kept, so the menu's history follows it"
      assert_equal [ doc.id ], Nibble::Records::Relation.where(source_type: "navigation", source_id: english.id).pluck(:target_id)
      assert_equal [ true, true ], person_and_app_can?("navigation.guide_menu.edit")
      assert_equal editor, roles(:editor).reload.abilities, "a wildcard already covers the new handle and is left alone"

      run_again

      assert_equal [ english.tree, french.tree ], [ english.reload.tree, french.reload.tree ]
      assert_equal %w[navigation.guide_menu.edit apps.connect], Nibble::Role.find_by!(handle: "specific").abilities
      assert_equal %w[navigation.guide_menu.edit], Nibble::Grant.find_by!(name: "Claude").abilities
    end
  end

  test "a rename leaves a locale where the new menu already has one, instead of overwriting it" do
    in_two_locales do
      old = save_menu("en", [ { "type" => "url", "title" => "Old", "url" => "/old" } ])
      moved = save_menu("fr", [ { "type" => "url", "title" => "Vieux", "url" => "/fr/old" } ])
      move_schema("navigation", "docs_menu", "guide_menu")
      kept = Nibble::Records::NavigationTree.create!(handle: "guide_menu", locale: "en", tree: [ { "type" => "url", "title" => "New", "url" => "/new" } ])
      migration("2026_10_30_rename_menu", { "rename_navigation" => { "from" => "docs_menu", "to" => "guide_menu" } })

      results = run_migrations

      assert_equal [ [ "rename navigation docs_menu to guide_menu, leaving en where guide_menu already has one", 1 ] ], results.first.counts
      assert_equal [ "docs_menu", "Old" ], [ old.reload.handle, old.tree.first["title"] ]
      assert_equal [ "guide_menu", "New" ], [ kept.reload.handle, kept.tree.first["title"] ]
      assert_equal "guide_menu", moved.reload.handle
    end
  end

  test "a deleted menu leaves no rows, history, drafts, relations or permissions behind" do
    doc = create_entry("docs", { "title" => "Guide" })
    menu = save_menu("en", [ { "type" => "entry", "id" => doc.id } ])
    Nibble::Records::Draft.create!(record: menu, data: { "tree" => [] })
    delegate("navigation.docs_menu.edit", "navigation.*.view")
    drop_schema("navigation", "docs_menu")
    migration("2026_10_30_drop_menu", { "delete_navigation" => { "navigation" => "docs_menu" } })

    assert_equal [ [ "delete navigation docs_menu", 1 ] ], run_migrations.first.counts

    assert_empty Nibble::Records::NavigationTree.where(handle: "docs_menu")
    assert_empty Nibble::Records::Revision.where(record_type: "navigation", record_id: menu.id)
    assert_empty Nibble::Records::Draft.where(record_type: "navigation", record_id: menu.id)
    assert_empty Nibble::Records::Relation.where(source_type: "navigation", source_id: menu.id)
    assert_equal %w[navigation.*.view apps.connect], Nibble::Role.find_by!(handle: "specific").abilities,
                 "a permission left on the handle would come back with any menu given that name later"
    assert_equal %w[navigation.*.view], Nibble::Grant.find_by!(name: "Claude").abilities
    assert_equal "Guide", doc.reload.title

    assert_equal [ [ "delete navigation docs_menu", 0 ] ], run_again.first.counts
  end

  test "a renamed global set keeps its values in every locale, and whoever could edit it still can" do
    global_schema("contact", "phone" => "text")
    in_two_locales do
      english = save_global("contact", "en", "phone" => "555 0100")
      french = save_global("contact", "fr", "phone" => "01 23 45")
      delegate("globals.contact.edit")
      @nibble_themes.join("records/schema/globals/contact.yml").delete
      global_schema("details", "phone" => "text")
      migration("2026_10_30_rename_contact", { "rename_global" => { "from" => "contact", "to" => "details" } })

      assert_empty Nibble::Drift.issues, "the pending rename answers the removed global set"

      assert_equal [ [ "rename global contact to details", 2 ] ], run_migrations.first.counts
      assert_equal [ "details", "555 0100" ], [ english.reload.handle, english.data["phone"] ]
      assert_equal [ "details", "01 23 45" ], [ french.reload.handle, french.data["phone"] ]
      assert english.revisions.any?
      assert_equal [ true, true ], person_and_app_can?("globals.details.edit")
      assert_empty Nibble::Drift.issues

      assert_equal [ [ "rename global contact to details", 0 ] ], run_again.first.counts
      assert_equal [ true, true ], person_and_app_can?("globals.details.edit")
    end
  end

  test "a deleted global set leaves no rows, history, relations or permissions behind" do
    global_schema("contact", "phone" => "text")
    global_schema("hours", "open" => "text")
    contact = save_global("contact", "en", "phone" => "555 0100")
    hours = save_global("hours", "en", "open" => "9–5")
    article = create_entry("articles", { "title" => "Linked" })
    Nibble::Records::Relation.create!(source: article, target_type: "global", target_id: contact.id, field: "related", locale: "en")
    delegate("globals.contact.edit")
    drop_schema("globals", "contact")
    migration("2026_10_30_drop_contact", { "delete_global" => { "global" => "contact" } })

    run_migrations

    assert_empty Nibble::Records::GlobalSet.where(handle: "contact")
    assert_empty Nibble::Records::Revision.where(record_type: "global", record_id: contact.id)
    assert_empty Nibble::Records::Relation.where(target_type: "global", target_id: contact.id)
    assert_equal %w[apps.connect], Nibble::Role.find_by!(handle: "specific").abilities
    assert_equal "9–5", hours.reload.data["open"], "only the named set goes"
    assert_empty Nibble::Drift.issues
  end

  test "a menu or global set still in the schema is never renamed away from or deleted, nor renamed to one it lacks" do
    save_menu("en", [ { "type" => "url", "title" => "Home", "url" => "/" } ])
    refusals = {
      { "rename_navigation" => { "from" => "docs_menu", "to" => "main" } } => "navigation 'docs_menu' is still in the schema",
      { "delete_navigation" => { "navigation" => "docs_menu" } } => "navigation 'docs_menu' is still in the schema",
      { "rename_navigation" => { "from" => "gone", "to" => "nowhere" } } => "navigation 'nowhere' isn't in the schema",
      { "rename_global" => { "from" => "site", "to" => "seo" } } => "global set 'site' is still in the schema",
      { "delete_global" => { "global" => "integrations" } } => "global set 'integrations' is still in the schema",
      { "rename_global" => { "from" => "gone", "to" => "nowhere" } } => "global set 'nowhere' isn't in the schema",
      { "delete_global" => {} } => "only deletes a global set"
    }

    refusals.each do |operation, message|
      migration("2026_10_30_refused", operation)
      assert_match message, assert_raises(Nibble::Error) { run_migrations }.message
    end
    assert Nibble::Records::NavigationTree.exists?(handle: "docs_menu")
  end

  # Abilities name the handle, so without this a rename leaves editors and apps locked out of the collection.
  test "a renamed collection carries its permissions and its agent access settings" do
    delegate("entries.docs.edit", "workflow.approve.docs")
    Nibble::AgentAccess.update!(areas: { "entries.docs" => { "read" => true, "write" => false } })
    move_schema("collections", "docs", "guides")
    migration("2026_10_30_rename_docs", { "rename_collection" => { "from" => "docs", "to" => "guides" } })

    run_migrations

    assert_equal [ true, false ], person_and_app_can?("entries.guides.edit"),
                 "an administrator who stopped apps writing to the collection still has them stopped under its new handle"
    assert_equal [ true, false ], person_and_app_can?("workflow.approve.guides")
    assert_equal %w[entries.guides.edit workflow.approve.guides], Nibble::Grant.find_by!(name: "Claude").abilities
    assert_nil Nibble::AgentAccess.settings.dig("areas", "entries.docs")
  end

  test "a collection merged into one that has records drops the old permissions rather than widen them to those records" do
    create_entry("docs", { "title" => "Merged" })
    create_entry("articles", { "title" => "Already here" })
    delegate("entries.docs.edit")
    drop_schema("collections", "docs")
    migration("2026_10_30_merge_docs", { "rename_collection" => { "from" => "docs", "to" => "articles" } })

    assert_match "dropping docs's permissions from 2 roles and apps", run_migrations.first.counts.first.first
    assert_equal [ false, false ], person_and_app_can?("entries.articles.edit")
    assert_equal %w[apps.connect], Nibble::Role.find_by!(handle: "specific").abilities
  end

  test "a dry run of a rename moves no menu and no permission" do
    menu = save_menu("en", [ { "type" => "url", "title" => "Home", "url" => "/" } ])
    delegate("navigation.docs_menu.edit")
    move_schema("navigation", "docs_menu", "guide_menu")
    migration("2026_10_30_rename_menu", { "rename_navigation" => { "from" => "docs_menu", "to" => "guide_menu" } })

    assert_equal 1, run_migrations(dry_run: true).first.counts.first.last
    assert_equal "docs_menu", menu.reload.handle
    assert_equal %w[navigation.docs_menu.edit apps.connect], Nibble::Role.find_by!(handle: "specific").abilities
  end

  test "nibble:check warns about a stored menu the schema no longer has, until a migration is written for it" do
    save_menu("en", [ { "type" => "url", "title" => "Home", "url" => "/" } ])
    drop_schema("navigation", "docs_menu")

    warning = Nibble::Check.run.warnings.find { |item| item.source == "navigation 'docs_menu'" }
    assert_match "isn't in the schema; add a rename_navigation or delete_navigation migration", warning&.message

    migration("2026_10_30_drop_menu", { "delete_navigation" => { "navigation" => "docs_menu" } })
    assert_nil Nibble::Check.run.warnings.find { |item| item.source == "navigation 'docs_menu'" }
  end

  # The check runs before content migrations on every deploy, so an error here would stop the very deploy that fixes it.
  test "a role naming a handle that a pending migration renames doesn't stop the deploy" do
    save_menu("en", [ { "type" => "url", "title" => "Home", "url" => "/" } ])
    Nibble::Role.create!(handle: "specific", title: "Specific", abilities: %w[navigation.docs_menu.edit])
    move_schema("navigation", "docs_menu", "guide_menu")

    assert(Nibble::Check.run.problems.any? { |problem| problem.message.include?("'navigation.docs_menu.edit' doesn't match") })

    migration("2026_10_30_rename_menu", { "rename_navigation" => { "from" => "docs_menu", "to" => "guide_menu" } })
    assert_not(Nibble::Check.run.problems.any? { |problem| problem.source == "role 'specific'" })
  end

  test "a site's own migrations belong to that site, not to whatever runs these tests" do
    site_layer = Nibble::ContentMigrations.layers.to_h.fetch(:site)

    assert_equal Nibble.config.site_schema_path, site_layer
    assert_not_equal Nibble.site_schema_path, site_layer,
                     "the schema layers are configured, so a real site's migrations cannot reach a fixture"
  end

  def links_schema
    field = ->(handle, type, **config) { { "handle" => handle, "field" => { "type" => type, **config.deep_stringify_keys } } }
    row = [ field.("link", "link"), field.("label", "text", required: true), field.("icon", "text") ]
    @nibble_themes.join("records/schema/globals").mkpath
    @nibble_themes.join("records/schema/globals/site.yml").write({ "title" => "Site", "blueprint" => { "title" => "Site", "tabs" => { "main" => { "sections" => [ { "fields" => [
      field.("apply_url", "link"), field.("seats", "integer", max: 10), field.("token", "secret"), field.("utility_links", "grid", fields: row),
      field.("blocks", "replicator", sets: { cta: { fields: row }, note: { fields: [ field.("link", "text") ] } })
    ] } ] } } } }.to_yaml)
    Nibble.reset_schema!
  end

  def set_apply_url(name, from: "/list-your-business", to: "/business")
    migration(name, { "set_value" => { "global" => "site", "field" => "apply_url", "from" => from, "to" => to } })
  end

  test "a link a site still holds at its old value is changed in every locale, with the old value kept in the history" do
    links_schema
    in_two_locales do
      english = save_global("site", "en", "apply_url" => "/list-your-business")
      french = save_global("site", "fr", "apply_url" => "/list-your-business")
      set_apply_url("2026_10_09_apply_url")

      results = run_migrations

      assert_equal [ [ "set site.apply_url in global #{english.id} (en), global #{french.id} (fr)", 2 ] ], results.first.counts
      assert_equal [ "/business", "/business" ], [ english.reload.data["apply_url"], french.reload.data["apply_url"] ]
      assert_equal [ "import", "set site.apply_url" ], [ english.revisions.last.kind, english.revisions.last.message ]
      assert_equal "/list-your-business", english.revisions.reverse_order.second.data["apply_url"]
    end
  end

  test "a value an editor changed since, or never filled, is left alone, because it isn't what the migration expects" do
    links_schema
    in_two_locales do
      edited = save_global("site", "en", "apply_url" => "/join-us")
      empty = save_global("site", "fr", "seats" => 4)
      revisions = Nibble::Records::Revision.count
      set_apply_url("2026_10_09_apply_url")

      assert_equal [ [ "set site.apply_url", 0 ] ], run_migrations.first.counts
      assert_equal [ "/join-us", nil ], [ edited.reload.data["apply_url"], empty.reload.data["apply_url"] ]
      assert_equal revisions, Nibble::Records::Revision.count
    end
  end

  test "running the same change again changes nothing, since nothing still holds the old value" do
    links_schema
    save_global("site", "en", "apply_url" => "/list-your-business")
    set_apply_url("2026_10_09_apply_url")
    run_migrations
    revisions = Nibble::Records::Revision.count

    set_apply_url("2026_10_10_apply_url_again")

    assert_equal [ [ "set site.apply_url", 0 ] ], run_migrations.first.counts
    assert_equal revisions, Nibble::Records::Revision.count
  end

  test "from is read the way the field stores its values, and a null from fills only what is empty" do
    links_schema
    in_two_locales do
      counted = save_global("site", "en", "seats" => 4)
      unset = save_global("site", "fr", "apply_url" => "/join-us")
      migration("2026_10_09_seats", { "set_value" => { "global" => "site", "field" => "seats", "from" => "4", "to" => 6 } })
      set_apply_url("2026_10_10_fill", from: nil, to: "/business")

      run_migrations

      assert_equal 6, counted.reload.data["seats"]
      assert_equal [ "/business", "/join-us" ], [ counted.data["apply_url"], unset.reload.data["apply_url"] ]
    end
  end

  test "row matching changes only the listed keys of the matching rows, and keeps their ids and other keys" do
    links_schema
    site = save_global("site", "en",
      "utility_links" => [ { "id" => "row00001", "link" => "/list-your-business", "label" => "List yours", "icon" => "shop" },
                           { "id" => "row00002", "link" => "/about", "label" => "About" } ],
      "blocks" => [ { "id" => "set00001", "type" => "cta", "link" => "/list-your-business", "label" => "List yours" },
                    { "id" => "set00002", "type" => "note", "link" => "/list-your-business" } ])
    operations = %w[utility_links blocks].map do |field|
      { "set_value" => { "global" => "site", "field" => field, "where" => { "link" => "/list-your-business" }, "to" => { "link" => "/business", "label" => "Business" } } }
    end
    migration("2026_10_11_links", *operations)

    run_migrations

    assert_equal [ { "id" => "row00001", "link" => "/business", "label" => "Business", "icon" => "shop" },
                   { "id" => "row00002", "link" => "/about", "label" => "About" } ], site.reload.data["utility_links"]
    assert_equal [ { "id" => "set00001", "type" => "cta", "link" => "/business", "label" => "Business" },
                   { "id" => "set00002", "type" => "note", "link" => "/list-your-business" } ], site.data["blocks"],
                 "a block whose set has no label isn't a row the change fits"

    migration("2026_10_12_links_again", *operations)
    assert_equal [ 0, 0 ], run_migrations.first.counts.map(&:last)
  end

  test "a collection's entries change in every locale, and a draft changes only while it still holds the old value" do
    in_two_locales do
      english = create_entry("articles", { "title" => "One", "summary" => "Old" })
      french = lifecycle(Nibble::Records::Entry.new(collection: "articles", locale: "fr"), :create, { "title" => "Un", "summary" => "Old" }).record
      mine = create_entry("articles", { "title" => "Two", "summary" => "Mine" })
      drafted, edited = %w[Three Four].map do |title|
        entry = publish_entry(create_entry("articles", { "title" => title, "summary" => "Old" }))
        lifecycle(entry.reload, :save, { "title" => "#{title} again" })
        entry.reload
      end
      edited.draft.update_columns(data: edited.draft.data.merge("summary" => "Rewritten"))
      migration("2026_10_13_summary", { "set_value" => { "collection" => "articles", "field" => "summary", "from" => "Old", "to" => "New" } })

      assert_equal 4, run_migrations.first.counts.sole.last

      assert_equal [ "New", "New", "Mine" ], [ english, french, mine ].map { |entry| entry.reload.data["summary"] }
      assert_equal [ "New", "New" ], [ drafted.reload.data["summary"], drafted.draft.data["summary"] ]
      assert_equal [ "New", "Rewritten" ], [ edited.reload.data["summary"], edited.draft.data["summary"] ]
    end
  end

  test "a taxonomy's terms change too" do
    @nibble_themes.join("records/schema/blueprints/taxonomies/tags/tag.yml").write({ "title" => "Tag", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "title", "field" => { "type" => "text", "required" => true } }, { "handle" => "colour", "field" => { "type" => "text" } }
    ] } ] } } }.to_yaml)
    Nibble.reset_schema!
    teal, red = [ %w[Design teal], %w[Colour red] ].map do |title, colour|
      lifecycle(Nibble::Records::Term.new(taxonomy: "tags"), :create, { "title" => title, "colour" => colour }).record
    end
    migration("2026_10_14_colour", { "set_value" => { "taxonomy" => "tags", "field" => "colour", "from" => "teal", "to" => "sea green" } })

    run_migrations

    assert_equal [ "sea green", "red" ], [ teal.reload.data["colour"], red.reload.data["colour"] ]
  end

  test "a set_value is refused when it couldn't change the value safely" do
    links_schema
    site = save_global("site", "en", "apply_url" => "/a")
    row = { "global" => "site", "field" => "utility_links", "where" => { "link" => "/a" } }
    refusals = {
      { "global" => "site", "from" => "/a", "to" => "/b" } => "needs a field",
      { "global" => "site", "field" => "apply_url", "to" => "/b" } => "needs one of from and where, not both",
      row.merge("from" => nil, "to" => { "link" => "/b" }) => "needs one of from and where, not both",
      { "global" => "site", "field" => "apply_url", "from" => "/a" } => "needs a to",
      { "global" => "site", "field" => "apply_url", "from" => "/a", "to" => "/a" } => "from and to are the same value",
      { "global" => "site", "field" => "seats", "from" => "5", "to" => 5 } => "from and to are the same value",
      { "global" => "site", "field" => "apply_url", "where" => { "link" => "/a" }, "to" => { "link" => "/b" } } => "where is only for a grid or replicator field",
      row.merge("to" => "/b") => "where and to each need a mapping of row keys",
      row.merge("to" => { "url" => "/b" }) => "url isn't a field of the rows of utility_links",
      row.merge("where" => { "href" => "/a" }, "to" => { "link" => "/b" }) => "href isn't a field of the rows of utility_links",
      { "global" => "site", "field" => "blocks", "where" => { "type" => "hero" }, "to" => { "link" => "/b" } } => "blocks has no set 'hero'",
      { "global" => "site", "field" => "phone", "from" => "/a", "to" => "/b" } => "phone isn't a field of site",
      { "collection" => "articles", "field" => "title", "from" => "One", "to" => "Two" } => "title isn't a field that can be set",
      { "global" => "site", "field" => "token", "from" => nil, "to" => "plain" } => "token isn't a field that can be set",
      { "global" => "site", "field" => "apply_url", "from" => "/a", "to" => "javascript:alert(1)" } => "to isn't a value apply_url accepts",
      { "global" => "site", "field" => "seats", "from" => 1, "to" => 11 } => "to isn't a value seats accepts",
      row.merge("to" => { "link" => "javascript:alert(1)" }) => "to isn't a value link accepts",
      row.merge("to" => { "label" => nil }) => "to isn't a value label accepts"
    }

    refusals.each do |operation, message|
      migration("2026_10_30_refused", { "set_value" => operation })
      assert_match message, assert_raises(Nibble::Error) { run_migrations }.message
    end
    assert_equal "/a", site.reload.data["apply_url"]
  end

  test "a dry run names each record and locale a set_value would change, and changes none of them" do
    links_schema
    in_two_locales do
      english = save_global("site", "en", "apply_url" => "/list-your-business")
      save_global("site", "fr", "apply_url" => "/join-us")
      set_apply_url("2026_10_09_apply_url")

      results = run_migrations(dry_run: true)

      assert_equal [ [ "set site.apply_url in global #{english.id} (en)", 1 ] ], results.first.counts
      assert_equal "/list-your-business", english.reload.data["apply_url"]
      assert_equal 0, Nibble::Records::ContentMigration.count
    end
  end

  def use_reference_sets
    use_library(quote: { library: true, own: %w[anchor heading], fields: [
      { handle: "words", field: { type: "textarea" } }, { handle: "tone", field: { type: "text" } },
      { handle: "heading", field: { type: "text" } }, { handle: "anchor", field: { type: "text" } }
    ] })
  end

  def move_quotes(map = { "summary" => "words", "title" => "heading" })
    migration("2026_12_31_library", { "move_to_library" => { "collection" => "articles", "field" => "source", "set" => "quote", "map" => map } })
    run_migrations
  end

  test "a reference collection becomes shared blocks, and every page keeps what it showed" do
    use_reference_sets
    praise = publish_entry(create_entry("articles", { "title" => "Praise", "summary" => "Superb" }))
    rows = [
      { "id" => "a", "type" => "quote", "source" => [ praise.id.to_s ], "anchor" => "top", "tone" => "dark" },
      { "id" => "b", "type" => "plain", "body" => "Between" },
      { "id" => "c", "type" => "quote", "source" => praise.id.to_s, "anchor" => "end", "tone" => "dark", "heading" => "Its own" },
      { "id" => "d", "type" => "quote", "source" => [ praise.id.to_s ], "tone" => "light", "enabled" => false },
      { "id" => "e", "type" => "quote", "words" => "Never shared" }
    ]
    page = legacy(create_entry("landing", { "title" => "Home" }), "blocks" => rows)

    results = move_quotes

    blocks = page.reload.data["blocks"]
    assert_equal %w[a b c d e], blocks.pluck("id")
    assert_equal [ "top", nil, "end", nil, nil ], blocks.pluck("anchor")
    assert_equal [ "Praise", nil, "Its own", "Praise", nil ], blocks.pluck("heading"), "a page's own heading stays, and an empty one is filled"
    assert_equal false, blocks[3]["enabled"]
    assert_equal rows.last, blocks.last
    assert_equal blocks[0]["shared"], blocks[2]["shared"], "the same content is one shared block"
    assert_equal [ [ "Praise", "dark", "Superb" ], [ "Praise (2)", "light", "Superb" ] ],
      Nibble::Records::LibraryBlock.live.order(:id).map { |block| [ block.title, *block.data.values_at("tone", "words") ] }
    assert Nibble::Records::Relation.exists?(source_id: page.id, target_type: "block", target_id: blocks[0]["shared"])
    assert_equal 1, results.first.counts.first.last
    assert_empty Nibble::ContentMigrations::Library.new("collection" => "articles", "field" => "source", "set" => "quote").rows(page.blueprint_fields, page.data, page).to_a - page.data.to_a
  end

  test "a row pointing at nothing published is left as it was and named, since there is nothing to share" do
    use_reference_sets
    draft = create_entry("articles", { "title" => "Draft", "summary" => "Soon" })
    page = legacy(create_entry("landing", { "title" => "Home" }), "blocks" => [ { "id" => "a", "type" => "quote", "source" => [ draft.id.to_s ] } ])

    message, = move_quotes.first.counts.first

    assert_equal [ draft.id.to_s ], page.reload.data["blocks"].first["source"]
    assert_match "leaving entry #{page.id} (en)", message
  end

  test "a value with nowhere to go stops the migration rather than being lost" do
    use_reference_sets
    praise = publish_entry(create_entry("articles", { "title" => "Praise", "summary" => "Superb" }))
    legacy(create_entry("landing", { "title" => "Home" }), "blocks" => [ { "id" => "a", "type" => "quote", "source" => [ praise.id.to_s ] } ])

    assert_match "articles.summary has a value and quote has no summary", assert_raises(Nibble::Error) { move_quotes({}) }.message
    assert_equal 0, Nibble::Records::LibraryBlock.count
  end

  test "text left behind in a row stays hidden where its entry was blank, as it was before the move" do
    use_reference_sets
    praise = publish_entry(create_entry("articles", { "title" => "Praise" }))
    page = legacy(create_entry("landing", { "title" => "Home" }),
      "blocks" => [ { "id" => "a", "type" => "quote", "source" => [ praise.id.to_s ], "words" => "Written before the entry was chosen", "tone" => "dark" } ])

    move_quotes

    block = Nibble::Records::LibraryBlock.find(page.reload.data["blocks"].first["shared"])
    assert_nil block.data["words"]
    assert_equal "dark", block.data["tone"], "what the entry never decided still comes from the row"
  end

  test "a renamed taxonomy keeps its terms, and the entries, roles and apps that use them" do
    term = create_term("Pricing")
    guide = create_entry("docs", { "title" => "Rates", "body" => "Text", "tags" => [ term.id.to_s ] })
    role = Nibble::Role.create!(handle: "tagger", title: "Tagger", abilities: %w[terms.tags.edit terms.*.view])
    replace_taxonomy("tags", "topics")
    migration("2026_12_31_topics", { "rename_taxonomy" => { "from" => "tags", "to" => "topics" } })
    assert_empty Nibble::Drift.issues.map(&:message), "a migration that answers the check isn't asked for again"

    run_migrations

    assert_equal "topics", term.reload.taxonomy
    assert_equal({ "topics" => [ term.id.to_s ] }, guide.reload.data.slice("tags", "topics"))
    assert_equal [ guide.id ], Nibble::Records::Relation.where(target_type: "term", target_id: term.id, field: "topics").pluck(:source_id)
    assert_equal %w[terms.*.view terms.topics.edit], role.reload.abilities.sort
    assert_empty Nibble::Drift.issues.map(&:message)
  end

  test "a taxonomy whose terms are in use is deleted only when told to, and then nothing points at them" do
    term = create_term("Pricing")
    guide = create_entry("docs", { "title" => "Rates", "body" => "Text", "tags" => [ term.id.to_s ] })
    role = Nibble::Role.create!(handle: "tagger", title: "Tagger", abilities: %w[terms.tags.edit terms.*.view])
    replace_taxonomy("tags")
    migration("2026_12_31_drop", { "delete_taxonomy" => { "taxonomy" => "tags" } })

    error = assert_raises(Nibble::Error) { run_migrations }
    assert_match "1 record still uses terms of tags; add force: true", error.message
    assert Nibble::Records::Term.exists?(term.id)

    migration("2026_12_31_drop", { "delete_taxonomy" => { "taxonomy" => "tags", "force" => true } })
    run_migrations

    assert_not Nibble::Records::Term.exists?(term.id)
    assert_not guide.reload.data.key?("tags")
    assert_empty Nibble::Records::Relation.where(target_type: "term", target_id: term.id)
    assert_equal %w[terms.*.view], role.reload.abilities
    assert_empty Nibble::Drift.issues.map(&:message)
  end

  def share_quotes(args = {}, dry_run: false)
    migration("2026_12_31_identical", { "share_identical" => { "set" => "quote", **args } })
    run_migrations(dry_run:)
  end

  test "blocks written out the same on several pages become one shared block, and no page shows anything else" do
    use_library
    superb = { "type" => "quote", "words" => "Superb" }
    home = legacy(create_entry("landing", { "title" => "Home" }), "blocks" => [ { "id" => "a", **superb, "anchor" => "top" }, { "id" => "b", "type" => "plain", "body" => "Between" } ])
    about = legacy(create_entry("landing", { "title" => "About" }), "blocks" => [ { "id" => "c", **superb, "article" => [], "enabled" => false }, { "id" => "d", "type" => "quote", "words" => "Said once" } ])
    before = [ home, about ].map { |page| Nibble::Presenter.present([ page.reload ]).first["blocks"] }

    results = share_quotes

    shared = Nibble::Records::LibraryBlock.live.sole
    assert_equal [ "Superb", { "words" => "Superb" } ], [ shared.title, shared.data ]
    assert_equal [ { "id" => "a", "type" => "quote", "anchor" => "top", "shared" => shared.id.to_s }, home.data["blocks"].last ], home.reload.data["blocks"]
    assert_equal [ { "id" => "c", "type" => "quote", "enabled" => false, "shared" => shared.id.to_s }, about.data["blocks"].last ], about.reload.data["blocks"]
    assert_equal before, [ home, about ].map { |page| Nibble::Presenter.present([ page.reload ]).first["blocks"].map { |row| row.except("shared") } }
    assert_equal [ [ "share identical quote blocks, as 1 shared block", 2 ] ], results.first.counts
  end

  test "copies are found in rich text, in other blocks and in drafts, and one already shared is used again" do
    use_library
    block = share_block("quote", { words: "Superb" })
    superb = { "type" => "quote", "words" => "Superb" }
    text = legacy(create_entry("landing", { "title" => "Home" }), "blocks" => [ { "id" => "a", "type" => "columns", "inner" => [ { "id" => "b", **superb } ] } ],
      "body" => [ { "type" => "set", "attrs" => { "id" => "c", "values" => superb } } ])
    draft = publish_entry(create_entry("landing", { "title" => "Later" }))
    lifecycle(draft, :save, "blocks" => [ { "id" => "d", **superb } ])

    share_quotes

    assert_equal block.id.to_s, text.reload.data.dig("blocks", 0, "inner", 0, "shared")
    assert_equal block.id.to_s, draft.reload.draft.data.dig("blocks", 0, "shared")
    assert_equal 1, Nibble::Records::LibraryBlock.count
  end

  test "different copies get a shared block each, languages stay apart, and one that can't be shared is named and left" do
    use_library
    rows = %w[Superb Superb Lovely Lovely].each_with_index.map { |words, index| { "id" => index.to_s, "type" => "quote", "words" => words } }
    bad = %w[x y].map { |id| { "id" => id, "type" => "quote", "anchor" => id } }
    page = legacy(create_entry("landing", { "title" => "Home" }), "blocks" => rows + bad)

    counts = share_quotes({ "name" => "Praise" }).first.counts

    assert_equal [ "Praise", "Praise (Home)" ], Nibble::Records::LibraryBlock.order(:id).pluck(:title)
    assert_equal bad, page.reload.data["blocks"].last(2)
    assert_match "leaving Praise (2) (words:", counts.first.first
  end

  test "a shared block is named after its words without the tokens, or after the field asked for" do
    use_library
    rows = [ "{loan_type} funding", "{phone}" ].flat_map { |words| Array.new(2) { { "type" => "quote", "words" => words } } }
    legacy(create_entry("landing", { "title" => "Home" }), "blocks" => rows.each_with_index.map { |row, index| { "id" => index.to_s, **row } })

    share_quotes

    assert_equal [ "Quote", "funding" ], Nibble::Records::LibraryBlock.pluck(:title).sort
    kind = { "display" => "Quote", "library" => true, "fields" => %w[kicker heading].map { |handle| { "handle" => handle, "field" => { "type" => "text" } } } << { "handle" => "photo", "field" => { "type" => "assets" } } }
    use_library("quote" => kind, "columns" => { "fields" => kind["fields"] })
    problem = ->(args) { Nibble::ContentMigrations::ShareIdentical.problem({ "set" => "quote", **args }) }
    assert_match "isn't a text field", problem.({ "name_from" => "photo" })
    assert_match "not both", problem.({ "name" => "A", "name_from" => "heading" })
    assert_nil problem.({ "name_from" => "heading" })
    named = Nibble::ContentMigrations::ShareIdentical.new({ "set" => "quote", "name_from" => "heading" })
    assert_equal "Why us", named.send(:first_words, { "kicker" => "New", "heading" => "Why us" })
  end

  test "sharing leaves records without the block unread" do
    use_library
    other = legacy(create_entry("landing", { "title" => "Other" }), "blocks" => [ { "id" => "a", "type" => "plain", "body" => "x" } ])
    page = legacy(create_entry("landing", { "title" => "Page" }), "blocks" => [ { "id" => "a", "type" => "quote", "words" => "x" } ])

    assert_equal [ page ], Nibble::Library::Copies.mentioning(Nibble::Records::Entry.all, "quote").to_a
    lifecycle(other, :save, "title" => "Other")
    lifecycle(publish_entry(other), :save, "blocks" => [ { "id" => "b", "type" => "quote", "words" => "x" } ])
    assert_includes Nibble::Library::Copies.mentioning(Nibble::Records::Entry.all, "quote").to_a, other
  end
end
