class CreateSubtitleVersions < ActiveRecord::Migration[8.1]
  def change
    create_table :subtitle_versions do |t|
      t.references :media_file, foreign_key: { on_delete: :nullify }
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :path, null: false
      t.text :body, null: false
      t.string :note
      t.string :status, null: false, default: "pending"
      t.string :error
      t.timestamps
    end
    add_index :subtitle_versions, :path
    add_column :media_files, :jellyfin_id, :string
  end
end
