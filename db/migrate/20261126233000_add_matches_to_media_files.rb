class AddMatchesToMediaFiles < ActiveRecord::Migration[8.1]
  def change
    change_table :media_files do |t|
      t.integer :arr_id              # Radarr movie id / Sonarr series id
      t.json :episode_ids, null: false, default: [] # Sonarr episodes in this file
      t.boolean :monitored
      t.integer :tmdb_id
      t.integer :tvdb_id
      t.string :original_lang        # ISO 639-2/T, from Radarr/Sonarr
      t.string :torrent_hash
      t.string :torrent_name
      t.string :requested_by         # Seerr
      t.datetime :requested_at
      t.datetime :matched_at
    end
  end
end
