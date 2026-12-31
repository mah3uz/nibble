require "test_helper"

class Nibble::ReplaceTest < ActiveSupport::TestCase
  include NibbleRecordsHelper
  include ActiveJob::TestHelper

  setup do
    schema = @nibble_themes.join("records", "schema")
    schema.join("blueprints/collections/articles/article.yml").write({ "title" => "Article", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "title", "field" => { "type" => "text" } },
      { "handle" => "slug", "field" => { "type" => "slug" } },
      { "handle" => "line", "field" => { "type" => "text" } },
      { "handle" => "words", "field" => { "type" => "markdown" } },
      { "handle" => "link", "field" => { "type" => "text", "input_type" => "url" } },
      { "handle" => "button", "field" => { "type" => "link" } },
      { "handle" => "kept", "field" => { "type" => "text", "edit_by" => "legal" } },
      { "handle" => "seo", "field" => { "type" => "seo" } },
      { "handle" => "rows", "field" => { "type" => "grid", "fields" => [ { "handle" => "cell", "field" => { "type" => "text" } } ] } },
      { "handle" => "body", "field" => { "type" => "rich_text", "sets" => { "note" => { "fields" => [ { "handle" => "note", "field" => { "type" => "textarea" } } ] } } } }
    ] } ] } } }.to_yaml)
    Nibble.reset_schema!
  end

  def editor = users(:editor)
  def article(values = {}) = create_entry("articles", { "title" => "Page" }.merge(values))
  def text(words, *marks) = { "type" => "text", "text" => words, "marks" => marks.map { |type| { "type" => type } }.presence }.compact
  def paragraph(*content) = { "type" => "paragraph", "content" => content }

  def search(find, replace = "", user: editor, sources: [], **options)
    Nibble::Replace.new({ "find" => find, "replace" => replace }.merge(options.stringify_keys), sources:, user:).call
  end

  def run_all(find, replace, user: editor, except: [], **options)
    found = search(find, replace, user:, **options)
    matches = found.groups.to_h { |record, list| [ "#{record.record_type}:#{record.id}", list.pluck("key") - except ] }.compact_blank
    perform_enqueued_jobs { Nibble::Records::TextReplacement.start(user, search: { "find" => find, "replace" => replace }.merge(options.stringify_keys), matches:) }.reload
  end

  def undo(run) = perform_enqueued_jobs { run.undo } && run.reload
  def view_only(*abilities) = editor.roles.each { |role| role.update!(abilities:) }

  test "words change in every kind of text, and nothing else does" do
    entry = article("title" => "Acme", "slug" => "acme", "line" => "Ask Acme at info@acme.com, acme.com/acme or https://acme.com/Acme", "link" => "https://acme.com",
      "words" => "[Acme](/acme) <b class=\"acme\">Acme</b> {global.acme.acme}", "seo" => { "title" => "Acme", "canonical" => "/acme" }, "rows" => [ { "cell" => "acme" } ],
      "body" => [ paragraph(text("Acme")), { "type" => "set", "attrs" => { "id" => "a1", "enabled" => true, "values" => { "type" => "note", "note" => "By Acme" } } } ])
    run_all("Acme", "Bolt")
    values = entry.reload.values

    assert_equal "Ask Bolt at info@acme.com, acme.com/acme or https://acme.com/Acme", values["line"]
    assert_equal "[Bolt](/acme) <b class=\"acme\">Bolt</b> {global.acme.acme}", values["words"]
    assert_equal [ "Bolt", "https://acme.com", "Bolt", "/acme", "Bolt" ], [ values["title"], values["link"], values["seo"]["title"], values["seo"]["canonical"], values["rows"].sole["cell"] ]
    assert_equal [ "Bolt", "By Bolt" ], [ values["body"].first.dig("content", 0, "text"), values["body"].last.dig("attrs", "values", "note") ]
    assert_equal "acme", entry.slug
  end

  test "words half in bold are found, and the rest of the sentence keeps its formatting" do
    entry = article("body" => [ paragraph(text("The "), text("Acme", "bold"), text(" Corp", "italic"), text(" way")) ])
    run_all("Acme Corp", "Bolt")

    assert_equal [ [ "The " ], [ "Bolt", "bold" ], [ " way" ] ], entry.reload.values["body"].sole["content"].map { |node| [ node["text"], node.dig("marks", 0, "type") ].compact }
  end

  test "case and whole words narrow the search, and special characters are only characters" do
    article("line" => "cat Cat category (cat)")
    count = ->(*args, **options) { search(*args, **options).total }

    assert_equal [ 4, 3, 3, 1 ], [ count.("cat"), count.("cat", match_case: true), count.("cat", whole_words: true), count.("(cat)") ]
    assert_equal 0, count.("c.t")
    assert_equal 1, count.("cat", "Cat", match_case: true, whole_words: true, sources: [ "collections.articles" ]) - 1
    assert_equal 0, count.("cat", sources: [ "taxonomies.tags" ])
  end

  test "a match left out stays, and one edited after the search is never touched" do
    entry = article("line" => "Acme and Acme")
    first, second = search("Acme").groups.sole.last.pluck("key")
    run_all("Acme", "Bolt", except: [ first ])
    assert_equal "Acme and Bolt", entry.reload.values["line"]

    lifecycle(entry, :save, "line" => "Acme and Acme!")
    result = Nibble::Lifecycle.call(entry.reload, :replace_text, { "search" => { "find" => "Acme", "replace" => "Bolt" }, "keys" => [ first, second ] }, actor: editor)
    assert_not result.ok?
    assert_equal "Acme and Acme!", entry.reload.values["line"]
  end

  test "a live page changes at once for someone who may publish, its draft stays a draft, and undo puts both back" do
    entry = publish_entry(article("line" => "Acme", "words" => "Acme"))
    lifecycle(entry, :save, "line" => "Acme soon")
    live, draft = entry.reload.values, entry.draft.data
    revisions = entry.revisions.maximum(:number)
    run = run_all("Acme", "Bolt")

    assert_empty run.problems
    assert_equal [ "Bolt", "Bolt", "Bolt soon" ], [ *entry.reload.values.values_at("line", "words"), entry.draft.data["line"] ]
    assert_equal revisions + 1, entry.revisions.maximum(:number)
    assert_equal [ "undone", [] ], undo(run).then { |done| [ done.status, done.problems ] }
    assert_equal [ live, draft ], [ entry.reload.values, entry.draft.data ]
  end

  test "without the right to publish the change waits in a draft, which undo takes away again" do
    entry = publish_entry(article("line" => "Acme"))
    view_only("entries.articles.view", "entries.articles.edit")
    run = run_all("Acme", "Bolt")

    assert_equal [ "Acme", "Bolt", false ], [ entry.reload.values["line"], entry.draft.data["line"], run.changes_made.sole["live"] ]
    undo(run)
    assert_nil Nibble::Records::Entry.find(entry.id).draft
  end

  test "undo keeps what was edited since, and says so" do
    entry = article("line" => "Acme", "words" => "Acme")
    run = run_all("Acme", "Bolt")
    lifecycle(entry.reload, :save, "line" => "Bolt, the newest")
    undo(run)

    assert_equal [ "Bolt, the newest", "Acme" ], entry.reload.values.values_at("line", "words")
    assert_match "edited since", run.problems.sole["message"]
  end

  test "only what the person may edit is offered" do
    article("line" => "Acme", "kept" => "Acme")
    assert_equal [ "Line" ], search("Acme").groups.sole.last.pluck("field")

    view_only("entries.articles.view")
    assert_equal 0, search("Acme").total
    assert_not Nibble::Replace.for?(editor)
  end

  test "one record that can't be saved doesn't stop the others" do
    blocked = article("line" => "Acme")
    other = article("title" => "Other", "line" => "Acme")
    found = search("Acme", "Bolt").groups.to_h { |record, list| [ "entry:#{record.id}", list.pluck("key") ] }
    lifecycle(blocked, :trash)
    run = perform_enqueued_jobs { Nibble::Records::TextReplacement.start(editor, search: { "find" => "Acme", "replace" => "Bolt" }, matches: found) }.reload

    assert_equal [ "done", 1, 1 ], [ run.status, run.changes_made.size, run.problems.size ]
    assert_equal "Bolt", other.reload.values["line"]
  end

  test "terms, and site settings, change and come back too" do
    term = create_term("Acme news")
    run = run_all("Acme", "Bolt")
    assert_equal "Bolt news", term.reload.title
    undo(run)
    assert_equal "Acme news", term.reload.title
  end

  def linked(words, href) = { "type" => "paragraph", "content" => [ { "type" => "text", "text" => words, "marks" => [ { "type" => "bold" }, { "type" => "link", "attrs" => { "href" => href } } ] } ] }

  test "links to a page change wherever they are and however they were written, and words that look the same don't" do
    own = Nibble.config.url.to_s.chomp("/")
    entry = article("line" => "Old is at /old", "link" => "#{own}/old/", "button" => "#{own}/old?a=1#top", "words" => "/old [this](/old#prices) and [that](/older) ![x](/old)",
      "body" => [ linked("here", "/old/"), linked("there", "/old/page"), { "type" => "set", "attrs" => { "id" => "a1", "enabled" => true, "values" => { "type" => "note", "note" => "/old" } } } ])
    before = entry.values
    run = run_all("/old", "/new", links: true)
    values = entry.reload.values

    assert_equal [ "Old is at /old", "#{own}/new", "/new?a=1#top", "/old [this](/new#prices) and [that](/older) ![x](/old)" ], values.values_at("line", "link", "button", "words")
    assert_equal [ "/new", "/old/page" ], values["body"].first(2).map { |node| node.dig("content", 0, "marks", 1, "attrs", "href") }
    assert_equal "/old", values["body"].last.dig("attrs", "values", "note")
    undo(run)
    assert_equal before, entry.reload.values
  end

  test "a link to one section, another site or a page that was taken down is found only as it was asked for" do
    article("button" => "/old#a", "words" => "[b](/old#b)")
    article("title" => "Second", "link" => "https://elsewhere.test/old", "button" => "entry::999")
    count = ->(find) { search(find, "/new", links: true).total }

    assert_equal [ 1, 2, 1, 1, 0 ], [ "/old#a", "/old", "https://elsewhere.test/old", "entry::999", "https://elsewhere.test" ].map(&count)
  end

  test "links can't be replaced with nothing or with something a page mustn't link to" do
    problem = ->(replace, links: true) { Nibble::Replace.problem({ "find" => "/old", "replace" => replace, "links" => links }) }

    assert_match "Say where", problem.("")
    assert problem.("javascript:alert(1)")
    assert_nil problem.("/new")
    assert_nil problem.("", links: false)
  end
end
