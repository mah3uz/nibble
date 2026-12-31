class NibbleCreateTextReplacements < ActiveRecord::Migration[8.1]
  def change
    create_table "text_replacements" do |t|
      t.json "changes_made", default: [], null: false
      t.datetime "created_at", null: false
      t.json "matches", default: {}, null: false
      t.json "problems", default: [], null: false
      t.json "search", default: {}, null: false
      t.string "status", default: "running", null: false
      t.datetime "updated_at", null: false
      t.integer "user_id", null: false
      t.index [ "user_id", "created_at" ], name: "index_text_replacements_on_user_id_and_created_at"
    end
    add_foreign_key "text_replacements", "nibble_users", column: "user_id", on_delete: :cascade
  end
end
