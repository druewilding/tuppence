class AddSeesNamesToConnectedApps < ActiveRecord::Migration[8.1]
  def change
    add_column :connected_apps, :sees_names, :boolean, null: false, default: false
  end
end
