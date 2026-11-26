class CreateSettingsTables < ActiveRecord::Migration[8.1]
  def change
    create_table :settings do |t|
      t.string :key, null: false, index: { unique: true }
      t.json :value
      t.timestamps
    end

    create_table :integrations do |t|
      t.string :kind, null: false, index: { unique: true }
      t.string :url
      t.text :credentials # encrypted JSON
      t.boolean :enabled, null: false, default: true
      t.timestamps
    end

    create_table :presets do |t|
      t.string :name, null: false, index: { unique: true }
      t.boolean :default, null: false, default: false
      t.json :values, null: false, default: {}
      t.timestamps
    end

    create_table :health_checks do |t|
      t.string :key, null: false, index: { unique: true }
      t.string :status, null: false # ok | warn | fail | skipped
      t.string :message
      t.string :fix
      t.json :details, null: false, default: {}
      t.datetime :checked_at, null: false
      t.timestamps
    end
  end
end
