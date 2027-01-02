# Which version of Tuppence each AI app connected to, as apps may only know what there was then. Nobody knows that for older ones.
class AddTuppenceVersionToConnectedApps < ActiveRecord::Migration[8.1]
  def change
    add_column :connected_apps, :tuppence_version, :string
  end
end
