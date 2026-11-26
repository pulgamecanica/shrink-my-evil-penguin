class CreateOperations < ActiveRecord::Migration[8.1]
  def change
    create_table :operations do |t|
      t.references :user, null: false, foreign_key: true
      t.references :preset, foreign_key: { on_delete: :nullify }
      t.json :settings, null: false, default: {}       # resolved preset + overrides, frozen on confirm
      t.json :media_file_ids, null: false, default: []
      t.string :status, null: false, default: "draft"  # draft | confirmed
      t.json :match_result, null: false, default: {}   # re-check of links for the selected files
      t.timestamps
    end
  end
end
