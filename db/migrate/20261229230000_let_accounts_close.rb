class LetAccountsClose < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :closed_on, :date
  end
end
