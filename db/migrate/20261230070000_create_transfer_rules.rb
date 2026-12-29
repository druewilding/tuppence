# What the owner has said about payments that leave one of their accounts and arrive in another.
class CreateTransferRules < ActiveRecord::Migration[8.1]
  def up
    create_table :transfer_rules do |t|
      t.references :user, null: false, foreign_key: true
      t.references :from_account, null: false, foreign_key: {to_table: :accounts, on_delete: :cascade}
      t.references :to_account, null: false, foreign_key: {to_table: :accounts, on_delete: :cascade}
      t.string :leaving_words, null: false
      t.string :arriving_words, null: false
      t.boolean :accepted, null: false
      t.timestamps
      t.index [:from_account_id, :to_account_id, :leaving_words, :arriving_words], unique: true, name: "index_transfer_rules_on_accounts_and_words"
    end

    # In SQL, because Rails would copy the whole table to add the foreign key, and dropping the old copy would take
    # every movement's entries with it.
    execute "ALTER TABLE movements ADD COLUMN transfer_rule_id integer REFERENCES transfer_rules(id) ON DELETE SET NULL"
    add_index :movements, :transfer_rule_id

    # What its payment was called, and its day, before it was joined into a transfer.
    add_column :bank_transactions, :description_before, :string
    add_column :bank_transactions, :date_before, :date
    # The ids of the ones that the owner has said aren't its other end.
    add_column :bank_transactions, :kept_apart_from, :json, null: false, default: []
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
