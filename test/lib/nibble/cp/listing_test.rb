require "test_helper"

class Nibble::Cp::ListingTest < ActiveSupport::TestCase
  include NibbleRecordsHelper

  def listing(user = users(:editor)) = Nibble::Cp::Listing.new(Nibble.schema.collection("articles"), user:, params: ActionController::Parameters.new({}))

  test "saved columns come back in the order they were arranged, and reset can still find the defaults" do
    Nibble::UserPreferences.set!(users(:editor), "listings.collections_articles.columns", %w[status image title])

    columns = listing.props["columns"]
    assert_equal %w[status image title], columns.select { |column| column["visible"] }.map { |column| column["handle"] }
    assert_equal %w[status image title], columns.first(3).map { |column| column["handle"] }
    assert columns.find { |column| column["handle"] == "title" }["default"]
    assert_not columns.find { |column| column["handle"] == "image" }["default"], "images stay hidden until someone asks for them"
  end

  test "an image column carries thumbnails the table can draw, not asset titles" do
    Nibble::UserPreferences.set!(users(:editor), "listings.collections_articles.columns", %w[title image])
    asset = create_asset({ "title" => "Hero" })
    create_entry("articles", { "title" => "With a picture", "image" => [ { "asset" => asset.id.to_s } ] })

    row = listing.props["rows"].find { |item| item["title"] == "With a picture" }
    assert_equal [ [ asset.thumbnail_url, "Hero" ] ], row["image"].map { |item| item.values_at("thumbnail", "title") }
    assert row["image"].first["url"].present?, "each thumbnail links to the file"
  end

  test "a page of rows costs the same handful of queries however many rows it holds" do
    Nibble::UserPreferences.set!(users(:editor), "listings.collections_articles.columns", %w[title image tags])
    tag = create_term("Design")
    count = lambda do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { listing.props }
      queries
    end
    add = ->(title) { create_entry("articles", { "title" => title, "image" => [ { "asset" => create_asset.id.to_s } ], "tags" => [ tag.id.to_s ] }) }

    add.("First")
    count.call
    few = count.call
    5.times { |index| add.("More #{index}") }

    assert_operator count.call, :<=, few, "images and tags are fetched once per page, not once per row"
  end

  def expiring_articles
    { "Running" => 1.day.from_now, "Over" => 1.minute.ago, "Endless" => nil }.each do |title, ends|
      create_entry("articles", { "title" => title }).update_columns(status: "published", published_at: 2.days.ago, unpublish_at: ends)
    end
  end

  def statuses(params = {})
    Nibble::Cp::Listing.new(Nibble.schema.collection("articles"), user: users(:admin), params:).props["rows"].to_h { |row| [ row["title"], row["status"] ] }
  end

  test "a collection that expires shows when each entry starts and ends, and one past its end says so before any job runs" do
    expiring_articles

    columns = listing.props["columns"].select { |column| column["visible"] }.to_h { |column| [ column["handle"], column["label"] ] }
    assert_equal %w[Starts Ends], columns.values_at("published_at", "unpublish_at")
    assert_equal({ "Running" => "published", "Over" => "ended", "Endless" => "published" }, statuses)
  end

  test "filtering by status agrees with the status each row shows" do
    expiring_articles

    assert_equal %w[Over], statuses("status" => "ended").keys
    assert_equal %w[Endless Running], statuses("status" => "published").keys.sort
  end

  test "a collection that never expires has no end column" do
    docs = Nibble::Cp::Listing.new(Nibble.schema.collection("docs"), user: users(:admin))
    assert_nil docs.props["columns"].find { |column| column["handle"] == "unpublish_at" }
  end
end
