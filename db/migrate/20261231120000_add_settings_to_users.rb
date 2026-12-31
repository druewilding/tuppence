# What the owner wants to see. Both are on until they say otherwise.
class AddSettingsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :ai_features, :boolean, null: false, default: true
    add_column :users, :number_labels, :boolean, null: false, default: true
  end
end
