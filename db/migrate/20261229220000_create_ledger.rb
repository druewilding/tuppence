# The double-entry ledger. Every movement of money has entries that cancel out in each currency: what leaves one
# account arrives in another.
class CreateLedger < ActiveRecord::Migration[8.1]
  def change
    create_table :accounts do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.string :name, null: false
      # Only the owner's own accounts have these two. The ledger's side of things can be in any currency.
      t.string :currency
      t.date :opened_on
      t.timestamps
      t.index [:user_id, :kind, :name], unique: true
      t.check_constraint "(kind IN ('spending', 'income', 'opening', 'exchange')) = (currency IS NULL)", name: "accounts_currency"
      t.check_constraint "(currency IS NULL) = (opened_on IS NULL)", name: "accounts_opened_on"
    end

    create_table :movements do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.date :date, null: false
      t.string :description, null: false
      t.timestamps
      t.index [:user_id, :date]
    end

    create_table :entries do |t|
      t.references :movement, null: false, foreign_key: {on_delete: :cascade}
      t.references :account, null: false, foreign_key: true
      t.bigint :minor_units, null: false
      t.string :currency, null: false
      t.check_constraint "minor_units <> 0", name: "entries_minor_units"
    end
  end
end
