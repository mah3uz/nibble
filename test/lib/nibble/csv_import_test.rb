require "test_helper"

class Nibble::CsvImportTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  setup do
    schema = @nibble_themes.join("records", "schema")
    schema.join("blueprints/collections/articles/article.yml").write({ "title" => "Article", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "title", "field" => { "type" => "text", "listable" => true } },
      { "handle" => "code", "field" => { "type" => "text", "listable" => true } },
      { "handle" => "price", "field" => { "type" => "decimal", "prepend" => "$", "min" => "1", "listable" => true } },
      { "handle" => "open", "field" => { "type" => "toggle", "listable" => true } },
      { "handle" => "size", "field" => { "type" => "select", "options" => { "s" => "Small", "l" => "Large" }, "listable" => true } },
      { "handle" => "visited", "field" => { "type" => "date", "listable" => true } },
      { "handle" => "tags", "field" => { "type" => "terms", "taxonomies" => [ "tags" ], "listable" => true } },
      { "handle" => "bio", "field" => { "type" => "rich_text", "listable" => true } },
      { "handle" => "internal", "field" => { "type" => "text", "read_only" => true } }
    ] } ] } } }.to_yaml)
    Nibble.reset_schema!
  end

  def editor = users(:editor)
  def item = Nibble.schema.collection("articles")
  def exported = Nibble::Cp::Listing.new(item, user: editor).to_csv
  def bio(text) = [ { "type" => "paragraph", "content" => [ { "type" => "text", "text" => text } ] } ]

  def import(csv, key: nil, apply: true)
    table = Nibble::CsvImport::Table.read(csv)
    mapping = Nibble::CsvImport.guess(table.headers, Nibble::CsvImport.columns(item, user: editor))
    run = Nibble::CsvImport.new(item, table, mapping:, key: key || (mapping.value?("id") ? "id" : "title"), user: editor)
    apply ? run.call : run.check
  end

  def edited(csv, &)
    rows = CSV.parse(csv, headers: true)
    rows.each(&)
    rows.to_csv
  end

  def full_entry(title = "Harbour")
    create_entry("articles", { "title" => title, "code" => "=1+1", "price" => 12.5, "open" => true, "size" => "s", "visited" => "2026-03-04",
      "tags" => [ create_term("Sea").id.to_s, create_term("Sun").id.to_s ], "bio" => bio("Long words. " * 30) })
  end

  test "a file the list exported changes nothing when it comes straight back" do
    live, draft = publish_entry(full_entry), create_entry("articles", { "title" => "Bare" })

    assert_no_difference -> { Nibble::Records::Revision.count } do
      assert_equal [ 2, 0, 0, 0 ], import(exported).values_at("unchanged", "changed", "added", "refused")
    end
    assert_nil live.reload.draft
    assert draft.reload.title
  end

  test "only the edited row changes, only in the edited cells, and a live entry's change waits in a draft" do
    entry = publish_entry(full_entry)
    other = create_entry("articles", { "title" => "Bare" })
    report = import(edited(exported) { |row| row["Price"] = "$14.00" if row["Title"] == "Harbour" })

    assert_equal [ 1, 1, 1 ], report.values_at("changed", "unchanged", "drafts")
    assert_equal [ "Price" ], report["changes"].sole["fields"]
    assert_equal [ 12.5, 14.0 ], [ entry.reload.values["price"], entry.draft.data["price"] ]
    assert_equal entry.values.except("price"), entry.draft.data.slice(*entry.values.except("price").keys), "the shortened text in the file must not replace the whole text"
    assert_equal 1, other.revisions.count
  end

  test "new rows become drafts, read the way people write them" do
    create_term("Sea")
    import("Title;Price;Open;Size;Visited;Tags;Bio\nPier;$3.50;yes;Large;31/12/2026;sea;**Bold** words\nQuay;2;No;s;04/03/2026;;\n")

    pier, quay = %w[Pier Quay].map { |title| Nibble::Records::Entry.find_by!(title:) }
    assert_equal [ "draft", 3.5, true, "l", "2026-12-31", 1 ], [ pier.status, *pier.values.values_at("price", "open", "size", "visited"), pier.values["tags"].size ]
    assert_equal "bold", pier.values["bio"].dig(0, "content", 0, "marks", 0, "type")
    assert_equal "2026-03-04", quay.values["visited"], "31/12 in the same column says the day comes first"
  end

  test "a row that can't be read is refused with its reason, and the others still go in" do
    report = import("Title,Price,Size,Visited,Tags\nA,cheap,,,\nB,,Huge,,\nC,,,04/03/2026,\nD,,,,Moon\nE,0.5,,,\n,1,,,\nF,2,s,2026-01-02,\n")

    assert_equal [ 1, 6 ], report.values_at("added", "refused")
    assert_equal [ 2, 3, 4, 5, 6, 7 ], report["problems"].pluck("row"), "row numbers are the spreadsheet's"
    [ /Price: “cheap”/, /Size: “Huge”/, /two different dates/, /Tags: .*Moon/, /at least|less than|minimum/i, /nothing in the column/ ].zip(report["problems"].pluck("message")) { |wanted, message| assert_match wanted, message }
  end

  test "checking says exactly what importing would do, and saves nothing" do
    full_entry
    csv = "Title,Price\nHarbour,$15.00\nNew,$2.00\nBad,x\n"

    checked = assert_no_difference([ -> { Nibble::Records::Entry.count }, -> { Nibble::Records::Revision.count }, -> { Nibble::Records::OutboxEvent.count } ]) { import(csv, apply: false) }
    assert_equal checked, import(csv)
    assert_equal 1, checked["changed"]
  end

  test "rows are matched by the chosen column, and one that fits two entries is refused" do
    create_entry("articles", { "title" => "One", "code" => "A1" })
    2.times { |number| create_entry("articles", { "title" => "Twin #{number}", "code" => "B2" }) }
    report = import("Code,Title\nA1,Renamed\nB2,Which\nA1,Again\n", key: "code")

    assert_equal [ 1, 2 ], report.values_at("changed", "refused")
    assert Nibble::Records::Entry.exists?(title: "Renamed")
  end

  test "an import does no more than the person may do" do
    create_entry("articles", { "title" => "Mine" })
    editor.roles.each { |role| role.update!(abilities: %w[entries.articles.view entries.articles.create]) }
    report = import("Title,Code\nMine,X\nNew,Y\n")

    assert_equal [ 1, 0, 1 ], report.values_at("added", "changed", "refused")
    assert_not_includes Nibble::CsvImport.columns(item, user: editor).map(&:handle), "internal"
  end

  test "a file from an older spreadsheet is read with its accents" do
    import("Title\nCafé".encode(Encoding::Windows_1252).b)
    assert Nibble::Records::Entry.exists?(title: "Café")
  end
end
