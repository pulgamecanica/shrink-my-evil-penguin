class CreateMediaFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :media_files do |t|
      t.string :path, null: false, index: { unique: true }
      t.string :library, null: false # movie | show
      t.bigint :size, null: false
      t.bigint :inode, null: false
      t.integer :nlink, null: false, default: 1
      t.datetime :mtime, null: false
      t.string :container
      t.json :probe                   # full ffprobe output, kept for the track plan
      t.string :probe_error
      t.string :video_codec
      t.integer :height
      t.float :duration
      t.json :audio, null: false, default: []     # [{ "lang", "codec", "channels" }]
      t.integer :subtitle_count, null: false, default: 0
      t.datetime :scanned_at, null: false
      t.timestamps
    end
  end
end
