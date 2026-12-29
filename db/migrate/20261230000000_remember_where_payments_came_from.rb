class RememberWherePaymentsCameFrom < ActiveRecord::Migration[8.1]
  def change
    # Which fetch an account's payments are being written by, so that one that's been replaced gives up.
    add_column :bank_accounts, :fetch_token, :string

    # The identification_hash of the account at the bank.
    add_column :bank_transactions, :source, :string, null: false, default: ""
    # It's from before the account starts here, rather than deleted by the owner.
    add_column :bank_transactions, :too_early, :boolean, null: false, default: false

    up_only do
      execute <<~SQL
        UPDATE bank_transactions SET source = COALESCE(
          (SELECT identification_hash FROM bank_accounts WHERE bank_accounts.account_id = bank_transactions.account_id), '')
      SQL
      execute <<~SQL
        UPDATE bank_transactions SET too_early = 1
        WHERE movement_id IS NULL AND date < (SELECT opened_on FROM accounts WHERE accounts.id = bank_transactions.account_id)
      SQL
    end
  end
end
