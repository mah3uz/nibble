require "test_helper"

class Nibble::FactsTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  PHONE = "{global.company.phone}"

  setup do
    schema = @nibble_themes.join("records", "schema")
    schema.join("globals").mkpath
    write(schema.join("globals/company.yml"), "Company", [
      { "handle" => "phone", "field" => { "type" => "text", "insertable" => true } },
      { "handle" => "rate", "field" => { "type" => "decimal", "prepend" => "$", "insertable" => true } },
      { "handle" => "hours", "field" => { "type" => "text", "insertable" => true } },
      { "handle" => "note", "field" => { "type" => "text" } }
    ], global: true)
    write(schema.join("blueprints/collections/articles/article.yml"), "Article", [
      { "handle" => "title", "field" => { "type" => "text" } },
      { "handle" => "line", "field" => { "type" => "text" } },
      { "handle" => "email", "field" => { "type" => "text", "input_type" => "email" } },
      { "handle" => "body", "field" => { "type" => "rich_text" } },
      { "handle" => "words", "field" => { "type" => "markdown" } },
      { "handle" => "seo", "field" => { "type" => "seo" } },
      { "handle" => "rows", "field" => { "type" => "grid", "fields" => [ { "handle" => "title", "field" => { "type" => "text" } } ] } }
    ])
    schema.join("search.yml").write({ "schema" => 1, "indexes" => { "site" => { "collections" => %w[articles] } } }.to_yaml)
    Nibble.reset_schema!
    @company = save_company("phone" => "02 5550 1234", "rate" => 12.5, "note" => "private")
  end

  def write(path, title, fields, global: false)
    blueprint = { "title" => title, "tabs" => { "main" => { "sections" => [ { "fields" => fields } ] } } }
    path.write((global ? { "schema" => 1, "title" => title, "blueprint" => blueprint } : blueprint).to_yaml)
  end

  def save_company(values)
    record = Nibble::Records::GlobalSet.find_or_initialize_by(handle: "company", locale: Nibble.config.default_locale.code)
    lifecycle(record, :save, record.values.merge(values)).record
  end

  def article(values) = publish_entry(create_entry("articles", { "title" => "Contact" }.merge(values)))
  def shown(entry) = Nibble::Presenter.present([ entry.reload ]).sole
  def paragraph(text, marks = nil) = [ { "type" => "paragraph", "content" => [ { "type" => "text", "text" => text, "marks" => marks }.compact ] } ]

  test "words name a setting in every kind of text, and follow it when it changes" do
    entry = article("line" => "Call #{PHONE}", "body" => paragraph("Ring #{PHONE}"), "words" => "**#{PHONE}** at {global.company.rate}",
      "seo" => { "description" => "Phone #{PHONE}" }, "rows" => [ { "title" => PHONE } ])
    read = -> { shown(entry).then { |page| [ page["line"], page["body"], page["words"].strip, page["seo"]["description"], page["rows"].sole["title"] ] } }

    assert_equal [ "Call 02 5550 1234", "<p>Ring 02 5550 1234</p>", "<p><strong>02 5550 1234</strong> at $12.50</p>", "Phone 02 5550 1234", "02 5550 1234" ], read.call
    save_company("phone" => "1300 000 000")
    assert_equal [ "Call 1300 000 000", "<p>Ring 1300 000 000</p>" ], read.call.first(2)
    assert_equal "Call #{PHONE}", entry.values["line"], "what is stored is the reference"
  end

  test "a page is found by the new words, and its cache is cleared, once the setting changes" do
    entry = article("line" => "Call #{PHONE}")
    found = ->(query) { Nibble::Search.search("site", query, locale: entry.locale).hits.any? }
    Nibble::Events.dispatch_pending
    assert found.call("5550")
    save_company("phone" => "wombatline")
    Nibble::Events.dispatch_pending

    assert found.call("wombatline")
    assert_not found.call("5550")
    tags = Nibble::Dependencies.track { shown(entry) }
    assert_includes Array(tags).flatten.map(&:to_s).join(" "), "global:company"
  end

  test "only a setting its developer offers is filled in, and code shows what was written" do
    literal = "{global.company.note} {global.company.gone} {global.integrations.key}"
    entry = article("line" => literal, "email" => "a@example.com", "words" => "`#{PHONE}`", "body" => paragraph(PHONE, [ { "type" => "code" } ]))

    assert_equal literal, shown(entry)["line"]
    assert_includes shown(entry)["words"], PHONE
    assert_equal "<p><code>#{PHONE}</code></p>", shown(entry)["body"]
  end

  test "a setting can't put markup into a page or read another setting" do
    save_company("phone" => "<script>x</script>{global.company.hours}", "hours" => "9 to 5")
    entry = article("body" => paragraph(PHONE))

    assert_equal "<p>&lt;script&gt;x&lt;/script&gt;{global.company.hours}</p>", shown(entry)["body"]
  end

  test "a slug never takes a setting, though it's a kind of text" do
    assert_not Nibble::Field.new("slug", { "type" => "slug" }).takes_facts?
    assert_predicate Nibble::Field.new("line", { "type" => "text" }), :takes_facts?
  end

  test "an empty setting leaves nothing behind and isn't offered" do
    entry = article("line" => "Open {global.company.hours}")
    assert_equal "Open ", shown(entry)["line"]
    assert_equal [ [ "company.phone", "02 5550 1234" ], [ "company.rate", "$12.50" ] ], Nibble::Facts.choices.select { |fact| fact["group"] == "Company" }.map { |fact| fact.values_at("ref", "value") }
  end

  test "the setting lists where it's used, and a reference to a field that is gone is reported" do
    entry = article("line" => PHONE, "words" => "{global.company.gone} and `{global.company.sample}`")

    assert_equal [ "Contact" ], Nibble::Cp::Usage.new(@company).items.pluck("title")
    assert_equal [ [ "fact", "Contact" ] ], Nibble::ContentCheck.new.findings.select { |found| found["kind"] == "fact" }.map { |found| found.values_at("kind", "title") }
    warnings = Nibble::Check.run.warnings.map(&:message).grep(/insertable field/)
    assert_equal 1, warnings.size
    assert_match "{global.company.gone}", warnings.sole
    assert entry
  end

  test "nibble:check refuses insertable where it can't work" do
    schema = @nibble_themes.join("records", "schema")
    write(schema.join("globals/company.yml"), "Company", [ { "handle" => "logo", "field" => { "type" => "assets", "insertable" => true } } ], global: true)
    write(schema.join("blueprints/collections/articles/article.yml"), "Article", [ { "handle" => "title", "field" => { "type" => "text", "insertable" => true } } ])
    Nibble.reset_schema!

    assert_equal 2, Nibble::Check.run.problems.map(&:message).grep(/can't be insertable/).size
  end
end
