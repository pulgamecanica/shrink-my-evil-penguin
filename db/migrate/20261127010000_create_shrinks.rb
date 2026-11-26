class CreateShrinks < ActiveRecord::Migration[8.1]
  ACTIVE = "status IN ('queued', 'running', 'waiting_storage', 'needs_attention', 'ready')"

  def change
    create_table :shrinks do |t|
      t.references :operation, null: false, foreign_key: true
      t.references :media_file, null: false, foreign_key: true
      t.json :tracks, null: false, default: []   # the plan, frozen when the operation was confirmed
      t.bigint :estimate_bytes
      t.string :stage, null: false, default: "preflight"
      t.string :status, null: false, default: "queued"
      t.float :progress, null: false, default: 0
      t.integer :eta_seconds
      t.string :detail                            # e.g. "38 MB/s", "1.4x"
      t.text :error
      t.string :worker_host
      t.json :snapshot, null: false, default: {}  # source inode/size/mtime at preflight
      t.bigint :output_bytes
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end
    # One active shrink per file: a database rule, not just app logic.
    add_index :shrinks, :media_file_id, unique: true, where: ACTIVE, name: "index_shrinks_one_active_per_file"

    create_table :shrink_events do |t|
      t.references :shrink, null: false, foreign_key: { on_delete: :cascade }
      t.string :stage
      t.string :level, null: false, default: "info"
      t.string :message, null: false
      t.datetime :created_at, null: false
    end
  end
end
