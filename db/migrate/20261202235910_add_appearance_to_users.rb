class AddAppearanceToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :appearance, :json, default: {}, null: false
  end
end
