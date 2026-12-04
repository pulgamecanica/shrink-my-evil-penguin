# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_02_235910) do
  create_table "health_checks", force: :cascade do |t|
    t.string "key", null: false
    t.string "status", null: false
    t.string "message"
    t.string "fix"
    t.json "details", default: {}, null: false
    t.datetime "checked_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_health_checks_on_key", unique: true
  end

  create_table "integrations", force: :cascade do |t|
    t.string "kind", null: false
    t.string "url"
    t.text "credentials"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind"], name: "index_integrations_on_kind", unique: true
  end

  create_table "media_files", force: :cascade do |t|
    t.string "path", null: false
    t.string "library", null: false
    t.bigint "size", null: false
    t.bigint "inode", null: false
    t.integer "nlink", default: 1, null: false
    t.datetime "mtime", null: false
    t.string "container"
    t.json "probe"
    t.string "probe_error"
    t.string "video_codec"
    t.integer "height"
    t.float "duration"
    t.json "audio", default: [], null: false
    t.integer "subtitle_count", default: 0, null: false
    t.datetime "scanned_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "arr_id"
    t.json "episode_ids", default: [], null: false
    t.boolean "monitored"
    t.integer "tmdb_id"
    t.integer "tvdb_id"
    t.string "original_lang"
    t.string "torrent_hash"
    t.string "torrent_name"
    t.string "requested_by"
    t.datetime "requested_at"
    t.datetime "matched_at"
    t.string "jellyfin_id"
    t.index ["path"], name: "index_media_files_on_path", unique: true
  end

  create_table "operations", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "preset_id"
    t.json "settings", default: {}, null: false
    t.json "media_file_ids", default: [], null: false
    t.string "status", default: "draft", null: false
    t.json "match_result", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["preset_id"], name: "index_operations_on_preset_id"
    t.index ["user_id"], name: "index_operations_on_user_id"
  end

  create_table "presets", force: :cascade do |t|
    t.string "name", null: false
    t.boolean "default", default: false, null: false
    t.json "values", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_presets_on_name", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "settings", force: :cascade do |t|
    t.string "key", null: false
    t.json "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_settings_on_key", unique: true
  end

  create_table "shrink_events", force: :cascade do |t|
    t.integer "shrink_id", null: false
    t.string "stage"
    t.string "level", default: "info", null: false
    t.string "message", null: false
    t.datetime "created_at", null: false
    t.index ["shrink_id"], name: "index_shrink_events_on_shrink_id"
  end

  create_table "shrinks", force: :cascade do |t|
    t.integer "operation_id", null: false
    t.integer "media_file_id", null: false
    t.json "tracks", default: [], null: false
    t.bigint "estimate_bytes"
    t.string "stage", default: "preflight", null: false
    t.string "status", default: "queued", null: false
    t.float "progress", default: 0.0, null: false
    t.integer "eta_seconds"
    t.string "detail"
    t.text "error"
    t.string "worker_host"
    t.json "snapshot", default: {}, null: false
    t.bigint "output_bytes"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "replacement_path"
    t.index ["media_file_id"], name: "index_shrinks_on_media_file_id"
    t.index ["media_file_id"], name: "index_shrinks_one_active_per_file", unique: true, where: "status IN ('queued', 'running', 'waiting_storage', 'needs_attention', 'ready')"
    t.index ["operation_id"], name: "index_shrinks_on_operation_id"
  end

  create_table "subtitle_versions", force: :cascade do |t|
    t.integer "media_file_id"
    t.integer "user_id"
    t.string "path", null: false
    t.text "body", null: false
    t.string "note"
    t.string "status", default: "pending", null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["media_file_id"], name: "index_subtitle_versions_on_media_file_id"
    t.index ["path"], name: "index_subtitle_versions_on_path"
    t.index ["user_id"], name: "index_subtitle_versions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "appearance", default: {}, null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  add_foreign_key "operations", "presets", on_delete: :nullify
  add_foreign_key "operations", "users"
  add_foreign_key "sessions", "users"
  add_foreign_key "shrink_events", "shrinks", on_delete: :cascade
  add_foreign_key "shrinks", "media_files"
  add_foreign_key "shrinks", "operations"
  add_foreign_key "subtitle_versions", "media_files", on_delete: :nullify
  add_foreign_key "subtitle_versions", "users", on_delete: :nullify
end
