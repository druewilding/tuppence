class AddLastTriedAtToBankAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :bank_accounts, :last_tried_at, :datetime
  end
end
