class AddReplacementPathToShrinks < ActiveRecord::Migration[8.1]
  def change
    add_column :shrinks, :replacement_path, :string
  end
end
