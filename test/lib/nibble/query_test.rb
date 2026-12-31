require "test_helper"

class Nibble::QueryTest < ActiveSupport::TestCase
  include NibbleStarterHelper

  setup { seed_starter_site }

  def run_query(spec, **context) = Nibble::Query.build(spec, Nibble::Query::Context.public(**context)).result
  def titles(spec, **context) = run_query(spec, **context).records.map(&:title)

  test "relation operators filter through the relations table: in, all and none" do
    assert_equal [ "Type scales", "Grids", "Colour theory" ], titles({ from: "entries:posts", where: { topics: { in: [ @design.id ] } } })
    assert_equal [ "Type scales" ], titles({ from: "entries:posts", where: { topics: { all: [ @design.id, @culture.id ] } } })
    assert_equal [ "Remote work" ], titles({ from: "entries:posts", where: { topics: { none: [ @design.id ] } } })
  end

  test "column operators, not, sort and limit combine" do
    spec = { from: "entries:posts", where: { published_at: { lte: "$now" }, title: { prefix: "G" } }, not: { id: @posts[0].id }, sort: "title:asc", limit: 5 }
    assert_equal [ "Grids" ], titles(spec)
    assert_equal [ "About", "Blog", "Home" ], titles({ from: "entries:pages", where: { parent_id: { null: true } }, sort: "title:asc" })
  end

  test "a blueprint field sorts as well as a column, so a collection can order on what it actually holds" do
    %w[delta alpha charlie bravo].each_with_index do |excerpt, index|
      @posts[index].update_columns(data: @posts[index].data.merge("excerpt" => excerpt))
    end

    assert_equal [ "Grids", "Type scales", "Remote work", "Colour theory" ],
      titles({ from: "entries:posts", sort: "excerpt:asc" }),
      "published_at and title are columns; an order the blueprint holds was unreachable before"
    assert_equal [ "Colour theory", "Remote work", "Type scales", "Grids" ],
      titles({ from: "entries:posts", sort: "excerpt:desc" })
  end

  test "a zoned date-time beside older UTC values sorts by instant, even in the hour the clocks repeat" do
    sydney = Nibble::Field.new("starts", { "type" => "date", "time_enabled" => true, "time_zone" => "Australia/Sydney" }).fieldtype
    values = [ "2026-04-04T15:45:00Z", sydney.process("2026-04-05T02:30"), sydney.process("2026-04-05T02:15"), sydney.process("2026-04-05T02:10:00+10:00") ]
    values.each_with_index { |value, index| @posts[index].update_columns(data: @posts[index].data.merge("excerpt" => value)) }

    assert_equal [ 2, 1, 0, 3 ].map { |index| @posts[index].title }, titles({ from: "entries:posts", sort: "excerpt:asc" }),
      "02:15 and 02:30 before the change, 02:45 stored earlier, then 02:10 after the clocks go back"
  end

  test "not leaves out only what matches, so an entry with no end date isn't taken for one that has ended" do
    @posts[0].update_columns(unpublish_at: 1.day.ago)
    @posts[1].update_columns(unpublish_at: 1.day.from_now)

    kept = titles({ from: "entries:posts", not: { unpublish_at: { lte: "$now" } } })
    assert_equal @posts.map(&:title).sort - [ @posts[0].title ], kept.sort
  end

  test "variables read from the current entry, term and declared params" do
    grids = @posts[1]
    spec = { from: "entries:posts", where: { topics: "$entry.topics" }, not: { id: "$entry.id" }, sort: "title:asc" }
    assert_equal [ "Colour theory", "Type scales" ], titles(spec, entry: grids)
    assert_equal [ "Remote work", "Type scales" ], titles({ from: "entries:posts", where: { topics: "$term" }, sort: "title:asc" }, term: @culture)
  end

  test "public queries never return drafts or trashed entries" do
    ok Nibble::Lifecycle.call(Nibble::Records::Entry.new(collection: "posts"), :create, { "title" => "Draft post" }, actor: Nibble::Principal.system)
    ok Nibble::Lifecycle.call(@posts[0], :unpublish, actor: Nibble::Principal.system)

    assert_equal [ "Type scales", "Remote work", "Grids" ], titles({ from: "entries:posts" })
  end

  test "pagination reports totals and reads its page from the declared param" do
    result = run_query({ from: "entries:posts", paginate: { per_page: 3, param: "p" } }, params: { "p" => "2" })
    assert_equal [ "Colour theory" ], result.records.map(&:title)
    assert_equal({ "current_page" => 2, "per_page" => 3, "total" => 4, "last_page" => 2 }, result.pagination)
  end

  test "offset starts a paginated listing after what a featured slot already shows, so no post repeats or goes missing" do
    all = titles({ from: "entries:posts" })
    spec = { from: "entries:posts", offset: 1, paginate: { per_page: 2 } }
    first = run_query(spec, params: { "page" => "1" })
    second = run_query(spec, params: { "page" => "2" })

    assert_equal all.drop(1), first.records.map(&:title) + second.records.map(&:title)
    assert_equal({ "current_page" => 1, "per_page" => 2, "total" => 3, "last_page" => 2 }, first.pagination)
    assert_equal 3, second.pagination["total"]
  end

  test "offset past the end of a paginated listing leaves nothing and one empty page" do
    result = run_query({ from: "entries:posts", offset: 10, paginate: { per_page: 2 } })
    assert_empty result.records
    assert_equal({ "current_page" => 1, "per_page" => 2, "total" => 0, "last_page" => 1 }, result.pagination)
  end

  test "counts gives each term its published entries, none for a term without any, and tags the counted collection" do
    lonely = term("Lonely")
    result, tags = Nibble::Dependencies.track { run_query({ from: "terms:topics", counts: "posts" }) }

    assert_equal({ @design.id => 3, @culture.id => 2, lonely.id => 0 }, result.counts)
    assert_includes tags, "collection:posts"
  end

  test "counts leaves out drafts for the public and trashed entries always" do
    ok Nibble::Lifecycle.call(@posts[0], :unpublish, actor: Nibble::Principal.system)
    ok Nibble::Lifecycle.call(@posts[1], :trash, actor: Nibble::Principal.system)

    assert_equal({ @design.id => 1, @culture.id => 2 }, run_query({ from: "terms:topics", counts: "posts" }).counts)
  end

  test "column-only field lists don't load the data column, the expensive part of a listing" do
    record = run_query({ from: "entries:posts", fields: %w[title uri], limit: 1 }).records.first
    assert_not record.has_attribute?(:data)
    assert run_query({ from: "entries:posts", fields: %w[title excerpt], limit: 1 }).records.first.has_attribute?(:data)
  end

  test "queries register the collection tag so listings are purged when any entry changes" do
    _, tags = Nibble::Dependencies.track { run_query({ from: "terms:topics" }) }
    assert_equal [ "taxonomy:topics" ], tags
  end

  test "invalid specs fail with the offending key" do
    {
      { from: "entries:nope" } => "from",
      { from: "search:nope", q: "x" } => "from",
      { from: "search:site" } => "q",
      { from: "search:site", q: "x", sort: "title:asc" } => "sort",
      { from: "entries:posts", where: { excerpt: "x" } } => "where.excerpt",
      { from: "entries:posts", where: { title: { like: "x" } } } => "where.title.like",
      { from: "entries:posts", where: { topics: { eq: 1 } } } => "where.topics.eq",
      { from: "entries:posts", paginate: { per_page: 500 } } => "paginate.per_page",
      { from: "entries:posts", sort: "nope:asc" } => "sort",
      { from: "entries:posts", include: [ "excerpt" ] } => "include",
      { from: "entries:posts", fields: [ "nope" ] } => "fields",
      { from: "entries:posts", limit: 5, paginate: { per_page: 5 } } => "paginate",
      { from: "entries:posts", counts: "posts" } => "counts",
      { from: "terms:topics", counts: "nope" } => "counts",
      { from: "entries:posts", order: "x" } => "order"
    }.each do |spec, key|
      error = assert_raises(Nibble::Query::Invalid, spec.inspect) { Nibble::Query::Spec.parse(spec) }
      assert_equal key, error.key, spec.inspect
    end
  end

  test "a block's own number decides how many entries it lists" do
    set = { "id" => "a", "type" => "latest_posts", "count" => "2" }
    assert_equal 2, run_query({ from: "entries:posts", limit: "$set.count" }, set:).records.size
    paged = run_query({ from: "entries:posts", paginate: { per_page: "$set.count" } }, set:)
    assert_equal 2, paged.pagination["per_page"]
    assert_equal 2, paged.records.size
  end

  test "an editor typing a number past the cap can't make a page load more than 100 entries" do
    spec = Nibble::Query::Spec.parse({ from: "entries:posts", limit: "$set.count" }, context: Nibble::Query::Context.public(set: { "count" => 500 }))
    assert_equal 100, spec.limit
    assert_equal 1, Nibble::Query::Spec.parse({ from: "entries:posts", limit: "$set.count" }, context: Nibble::Query::Context.public(set: { "count" => -3 })).limit
  end

  # A block saved before its count field existed has it blank, and must neither vanish nor load a whole collection.
  test "a blank count takes the sidecar's default, or 100 without one, so the block still renders within the cap" do
    spec = ->(raw, set) { Nibble::Query::Spec.parse({ from: "entries:posts" }.merge(raw), context: Nibble::Query::Context.public(set:)) }
    assert_equal 3, spec.({ limit: { from: "$set.count", default: 3 } }, { "count" => "" }).limit
    assert_equal 2, spec.({ limit: { from: "$set.count", default: 3 } }, { "count" => "2" }).limit, "the editor's number wins over the default"
    assert_equal 100, spec.({ limit: "$set.count" }, { "count" => "" }).limit
    assert_equal 100, spec.({ limit: "$set.count" }, { "count" => "lots" }).limit
    assert_equal 12, spec.({ paginate: { per_page: "$set.count" } }, {}).paginate["per_page"]
    assert_equal 6, spec.({ paginate: { per_page: { from: "$set.count", default: 6 } } }, {}).paginate["per_page"]
    assert_equal 2, run_query({ from: "entries:posts", limit: { from: "$set.count", default: 2 } }, set: {}).records.size
  end

  test "a default is a number within the cap, beside a block or entry variable" do
    invalid = ->(limit) { assert_raises(Nibble::Query::Invalid) { Nibble::Query::Spec.parse({ from: "entries:posts", limit: }) }.key }
    assert_equal "limit.default", invalid.({ from: "$set.count", default: 500 })
    assert_equal "limit.default", invalid.({ from: "$set.count", default: "three" })
    assert_equal "limit", invalid.({ from: 3, default: 3 })
    assert_equal "limit", invalid.({ from: "$set.count", fallback: 3 })
  end

  test "limit variables are limited to the block or entry, and literals stay strict" do
    assert_equal "limit", assert_raises(Nibble::Query::Invalid) { Nibble::Query::Spec.parse({ from: "entries:posts", limit: "$params.n" }) }.key
    assert_equal "limit", assert_raises(Nibble::Query::Invalid) { Nibble::Query::Spec.parse({ from: "entries:posts", limit: 500 }) }.key
    assert_equal "paginate", assert_raises(Nibble::Query::Invalid) { Nibble::Query::Spec.parse({ from: "entries:posts", limit: "$set.count", paginate: { per_page: 5 } }) }.key
    assert_nothing_raised { Nibble::Query::Spec.parse({ from: "entries:posts", limit: "$entry.count", paginate: nil }) }
  end

  # Only a structured collection has a tree, so asking another source for children would quietly give nothing.
  test "children can be included only from a structured collection" do
    assert_equal [ "children" ], Nibble::Query::Spec.parse({ from: "entries:pages", include: [ "children" ] }).include
    [ "entries:posts", "terms:topics" ].each do |from|
      error = assert_raises(Nibble::Query::Invalid) { Nibble::Query::Spec.parse({ from:, include: [ "children" ] }) }
      assert_match "only for entries of a structured collection", error.message, from
    end
  end

  def with_choices
    path = Rails.root.join("test/nibble_themes/starter/schema/blueprints/collections/posts/post.yml")
    themes = Pathname(Dir.mktmpdir("nibble-choices"))
    FileUtils.cp_r(Rails.root.join("test/nibble_themes/starter"), themes.join("starter"))
    blueprint = YAML.safe_load(path.read)
    blueprint["tabs"]["main"]["sections"].first["fields"].push(
      { "handle" => "featured", "field" => { "type" => "toggle" } },
      { "handle" => "tone", "field" => { "type" => "select", "options" => { "calm" => "Calm", "loud" => "Loud" } } },
      { "handle" => "moods", "field" => { "type" => "select", "multiple" => true, "options" => { "a" => "A" } } }
    )
    themes.join("starter/schema/blueprints/collections/posts/post.yml").write(blueprint.to_yaml)
    use_nibble_starter(themes_path: themes)
    yield
  ensure
    FileUtils.rm_rf(themes) if themes
  end

  def set_data(post, values) = post.update_columns(data: post.data.merge(values))

  test "a toggle filters a query, and a post saved before the toggle existed counts as off" do
    with_choices do
      set_data(@posts[0], "featured" => true)
      set_data(@posts[1], "featured" => false)

      assert_equal [ @posts[0].title ], titles({ from: "entries:posts", where: { featured: true } })
      others = @posts.map(&:title).sort - [ @posts[0].title ]
      assert_equal others, titles({ from: "entries:posts", where: { featured: false }, sort: "title:asc" })
      assert_equal others, titles({ from: "entries:posts", not: { featured: true }, sort: "title:asc" })
      assert_equal others, titles({ from: "entries:posts", where: { featured: { ne: true } }, sort: "title:asc" })
      assert_equal 4, titles({ from: "entries:posts", where: { featured: { in: [ true, false ] } } }).size
      assert_empty titles({ from: "entries:posts", where: { featured: { in: [] } } })
    end
  end

  test "a field with one choice filters a query, from a block's own choice too" do
    with_choices do
      set_data(@posts[0], "tone" => "calm")
      set_data(@posts[1], "tone" => "loud")

      assert_equal [ @posts[0].title ], titles({ from: "entries:posts", where: { tone: "$set.tone" } }, set: { "tone" => { "value" => "calm", "label" => "Calm" } })
      assert_equal @posts.first(2).map(&:title).sort, titles({ from: "entries:posts", where: { tone: { in: %w[calm loud] } }, sort: "title:asc" })
      assert_equal @posts.map(&:title).sort - [ @posts[1].title ], titles({ from: "entries:posts", where: { tone: { ne: "loud" } }, sort: "title:asc" })
      assert_equal @posts.first(2).map(&:title).sort, titles({ from: "entries:posts", where: { tone: { null: false } }, sort: "title:asc" })

      error = assert_raises(Nibble::Query::Invalid) { run_query({ from: "entries:posts", where: { moods: "a" } }) }
      assert_match "holds several values", error.message
    end
  end

  test "entries picked in a block come back in full, in the order they were picked" do
    picks = [ @posts[2], @posts[0], @posts[3] ]
    summaries = picks.map { |post| { "id" => post.id, "title" => post.title } }
    spec = { from: "entries:posts", where: { id: { in: "$set.picks" } }, sort: "picked" }

    assert_equal picks.map(&:title), titles(spec, set: { "picks" => summaries })
    assert_equal [ picks.first.title ], titles(spec, set: { "picks" => summaries.first }), "a field that holds one pick works the same"
    assert_empty titles(spec, set: { "picks" => [] })
    assert_equal "sort", assert_raises(Nibble::Query::Invalid) { run_query({ from: "entries:posts", sort: "picked" }) }.key
  end

  test "a query with a when runs only for a block set that way, and keeps its shape when it doesn't" do
    spec = { from: "entries:posts", when: { show: "featured" } }
    chosen = { "show" => { "value" => "featured", "label" => "Featured" } }

    assert_equal 4, titles(spec, set: chosen).size
    assert_queries_count(0) { assert_empty titles(spec, set: { "show" => { "value" => "latest", "label" => "Latest" } }) }
    assert_equal 4, titles({ from: "entries:posts", when: { unless: { show: "featured" } } }, set: {}).size
    paged = run_query(spec.merge(paginate: { per_page: 2 }), set: {})
    assert_equal({ "current_page" => 1, "per_page" => 2, "total" => 0, "last_page" => 1 }, paged.pagination)
    assert_equal "when", assert_raises(Nibble::Query::Invalid) { run_query({ from: "entries:posts", when: "featured" }) }.key
  end
end
