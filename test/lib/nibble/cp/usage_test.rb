require "test_helper"

class Nibble::Cp::UsageTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  setup do
    @tag = create_term("Design")
    @first = create_entry("articles", { "title" => "First", "tags" => [ @tag.id.to_s ] })
    @second = create_entry("articles", { "title" => "Second", "tags" => [ @tag.id.to_s ] })
  end

  def relate(source, field, target)
    Nibble::Records::Relation.create!(source_type: source.record_type, source_id: source.id, field:, locale: "en", target_type: target.record_type, target_id: target.id)
  end

  def props(user = users(:admin)) = Nibble::Cp::Usage.new(@tag).props(user)

  test "each place is counted once however many of its fields point here, so the number is how many pages change" do
    relate(@first, "featured_tag", @tag)

    assert_equal 2, props["total"]
    assert_equal %w[First Second], props["items"].pluck("title").sort
    assert_equal({ @tag.id => 2 }, Nibble::Cp::Usage.counts("term", [ @tag.id ]))
  end

  test "a trashed page doesn't count, since nobody sees it" do
    assert Nibble::Lifecycle.call(@first, :trash, {}, actor: users(:admin)).ok?

    assert_equal [ "Second" ], props["items"].pluck("title")
    assert_equal({ @tag.id => 1 }, Nibble::Cp::Usage.counts("term", [ @tag.id ]))
  end

  test "someone who can't see those pages learns how many there are, not what they are called" do
    users(:author).roles.each { |role| role.update!(abilities: %w[terms.tags.view]) }

    assert_equal({ "total" => 2, "items" => [] }, props(users(:author).reload))
  end

  test "a list can be ordered by how much each item is used" do
    unused = create_term("Unused")
    Nibble::UserPreferences.set!(users(:admin), "listings.taxonomies_tags.columns", %w[title used_by])
    rows = lambda do |dir|
      Nibble::Cp::Listing.new(Nibble.schema.taxonomy("tags"), user: users(:admin), params: { sort: "used_by", dir: }).props["rows"].map { |row| row.values_at("title", "used_by") }
    end

    assert_equal [ [ "Design", 2 ], [ unused.title, 0 ] ], rows.("desc").values_at(0, -1)
    assert_equal [ "Design", 2 ], rows.("asc").last
  end

  test "the column stays out of the way until someone asks for it" do
    column = Nibble::Cp::Listing.new(Nibble.schema.collection("articles"), user: users(:admin)).props["columns"].find { |item| item["handle"] == "used_by" }

    assert_not column["visible"]
    assert column["sortable"]
  end
end
