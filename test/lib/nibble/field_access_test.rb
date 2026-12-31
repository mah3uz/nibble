require "test_helper"

class Nibble::FieldAccessTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  setup do
    schema = @nibble_themes.join("records", "schema")
    set = { "note" => { "fields" => [ { "handle" => "words", "field" => { "type" => "text" } }, { "handle" => "anchor", "field" => { "type" => "text", "edit_by" => "layout" } } ] } }
    schema.join("blueprints/collections/articles/article.yml").write({ "title" => "Article", "tabs" => { "main" => { "sections" => [ { "fields" => [
      { "handle" => "title", "field" => { "type" => "text" } },
      { "handle" => "tracking", "field" => { "type" => "text", "edit_by" => "tracking", "advanced" => true } },
      { "handle" => "blocks", "field" => { "type" => "replicator", "sets" => set } },
      { "handle" => "story", "field" => { "type" => "rich_text", "sets" => set.deep_dup } }
    ] } ] } } }.to_yaml)
    Nibble.reset_schema!
  end

  def editor = users(:editor)
  def allow(*abilities) = editor.roles.first.update!(abilities: editor.roles.first.abilities + abilities).then { editor.reload }
  def node(id, words, anchor) = { "type" => "set", "attrs" => { "id" => id, "values" => { "type" => "note", "words" => words, "anchor" => anchor } } }

  def article
    create_entry("articles", { "title" => "One", "tracking" => "T-1", "blocks" => [ { "id" => "b1", "type" => "note", "words" => "Hi", "anchor" => "top" } ], "story" => [ node("s1", "Hi", "top") ] })
  end

  CHANGED = { "tracking" => "T-2", "blocks" => [ { "id" => "b1", "type" => "note", "words" => "Hello", "anchor" => "moved" } ] }.freeze

  test "without the permission a crafted save changes the words and nothing else, at any depth" do
    entry = article
    result = lifecycle(entry, :save, CHANGED.merge("story" => [ node("s1", "Hello", "moved"), node("s2", "New", "mine") ]), actor: editor)

    values = entry.reload.values
    assert_equal [ "T-1", "Hello", "top" ], [ values["tracking"], *values["blocks"].first.values_at("words", "anchor") ]
    assert_equal [ [ "Hello", "top" ], [ "New", nil ] ], values["story"].map { |one| one.dig("attrs", "values").values_at("words", "anchor") }
    assert_includes result.ignored, "tracking"
    assert_includes result.ignored, "blocks.0.anchor"
  end

  test "each name opens only its own fields" do
    allow("fields.tracking")
    entry = article
    lifecycle(entry, :save, CHANGED, actor: editor)

    assert_equal [ "T-2", "top" ], [ entry.reload.values["tracking"], entry.values["blocks"].first["anchor"] ]
  end

  test "restoring a version, a bulk edit and an app acting for the person are held to it too" do
    entry = article
    first = entry.revisions.order(:id).first
    lifecycle(entry, :save, { "title" => "Two", "tracking" => "T-2" })
    lifecycle(entry.reload, :revert, { "revision_id" => first.id }, actor: editor)
    assert_equal [ "One", "T-2" ], [ entry.reload.title, entry.values["tracking"] ]

    assert_not Nibble::Lifecycle.call(entry, :set_field, { "field" => "tracking", "value" => "T-9" }, actor: editor).ok?
    assert_equal "T-2", entry.reload.values["tracking"]
  end

  test "an administrator and Nibble itself aren't held to it" do
    entry = article
    lifecycle(entry, :save, { "tracking" => "T-3" }, actor: users(:admin))
    assert_equal "T-3", entry.reload.values["tracking"]
  end

  test "Roles lists each permission once with the fields it opens, nested ones included" do
    group = Nibble::Access::Catalogue.groups.find { |one| one["handle"] == "fields" }

    assert_equal %w[fields.* fields.layout fields.tracking], group["abilities"].pluck("value")
    assert_match "Anchor", group["abilities"][1]["description"]
    assert_includes Nibble::Access::Catalogue.abilities, "fields.tracking"
  end

  test "the editor draws a field as read-only for those who can't change it" do
    field = article.blueprint_fields
    drawn = ->(user) { Nibble::Current.set(session: Nibble::Session.new(user:)) { field.get("tracking").to_publish_h.slice("read_only", "advanced") } }

    assert_equal({ "read_only" => true, "advanced" => true }, drawn.(editor))
    assert_equal({ "read_only" => false, "advanced" => true }, drawn.(users(:admin)))
  end
end
