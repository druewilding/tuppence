# Payments fetched from the owner's banks. A connection is one approval at one bank, which can cover several accounts.
class CreateBankConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :bank_connections do |t|
      t.references :user, null: false, foreign_key: true
      t.string :bank_name, null: false
      t.string :country, null: false
      # Until the owner comes back from their bank, there's only this, to recognise the answer by.
      t.string :state_digest, index: {unique: true}
      t.string :session_id
      t.datetime :valid_until
      # When the bank said that it no longer lets Tuppence in.
      t.datetime :ended_at
      t.timestamps
    end

    # An account at the bank. The owner chooses which of their accounts in Tuppence it belongs to, if any.
    create_table :bank_accounts do |t|
      t.references :bank_connection, null: false, foreign_key: true
      t.references :account, foreign_key: {on_delete: :nullify}, index: {unique: true}
      # The first changes with each approval, and the second stays the same.
      t.string :uid
      t.string :identification_hash, null: false, index: true
      t.string :label, null: false
      t.string :number_ending
      t.string :currency, null: false
      t.string :kind, null: false
      # Whether the first fetch should work out when the account starts and what was in it.
      t.boolean :sets_start, null: false, default: false
      t.datetime :fetching_since
      t.datetime :last_fetched_at
      t.integer :last_added
      t.integer :last_unreadable
      t.string :problem
      t.bigint :balance_minor_units
      # The balance is from the end of this day, or from the last fetch if there isn't one.
      t.date :balance_on
      t.timestamps
    end

    # What the bank said about each payment, kept as it was. It stays if its movement is deleted, so that the payment
    # doesn't come back.
    create_table :bank_transactions do |t|
      t.references :account, null: false, foreign_key: {on_delete: :cascade}, index: false
      t.references :movement, foreign_key: {on_delete: :nullify}, index: false
      t.date :date, null: false
      t.bigint :minor_units, null: false
      t.json :details, null: false
      t.datetime :created_at, null: false
      t.index [:account_id, :date]
      t.index [:movement_id, :account_id]
    end
  end
end
