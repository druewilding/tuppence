# The days that Monzo wouldn't give payments for any more, until the owner approves it again.
class AddMissingDaysToBankAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :bank_accounts, :missing_from, :date
    add_column :bank_accounts, :missing_until, :date
  end
end
