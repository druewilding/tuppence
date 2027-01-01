# Which currency the owner wants to see first. It's empty until they choose one.
class AddMainCurrencyToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :main_currency, :string
  end
end
