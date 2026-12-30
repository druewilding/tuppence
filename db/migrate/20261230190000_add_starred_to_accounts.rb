# The accounts the owner uses most, which come first and are on the home page.
class AddStarredToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :starred, :boolean, null: false, default: false
  end
end
