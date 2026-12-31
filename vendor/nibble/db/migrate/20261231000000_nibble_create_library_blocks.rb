class NibbleCreateLibraryBlocks < ActiveRecord::Migration[8.1]
  def change
    create_table "library_blocks" do |t|
      t.datetime "created_at", null: false
      t.integer "created_by_id"
      t.json "data", default: {}, null: false
      t.datetime "deleted_at"
      t.string "locale", null: false
      t.integer "lock_version", default: 0, null: false
      t.datetime "published_at"
      t.string "set_handle", null: false
      t.string "slug", null: false
      t.string "status", default: "draft", null: false
      t.string "title"
      t.datetime "updated_at", null: false
      t.integer "updated_by_id"
      t.string "uuid", null: false
      t.index [ "deleted_at" ], name: "index_library_blocks_on_deleted_at"
      t.index [ "set_handle", "locale", "slug" ], name: "index_library_blocks_on_set_handle_and_locale_and_slug", unique: true, where: "deleted_at IS NULL"
      t.index [ "uuid" ], name: "index_library_blocks_on_uuid", unique: true
    end
  end
end
