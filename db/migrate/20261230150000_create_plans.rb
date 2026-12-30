# What the owner expects to happen to their money before the next payday.
class CreatePlans < ActiveRecord::Migration[8.1]
  def change
    create_table :plans do |t|
      t.references :user, null: false, foreign_key: true
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.timestamps
    end

    create_table :plan_accounts do |t|
      t.references :plan, null: false, foreign_key: {on_delete: :cascade}
      t.references :account, null: false, foreign_key: {on_delete: :cascade}
      t.index [:plan_id, :account_id], unique: true
    end

    create_table :plan_lines do |t|
      t.references :plan, null: false, foreign_key: {on_delete: :cascade}
      t.references :account, null: false, foreign_key: {on_delete: :cascade}
      # Where it goes, if that's another of the owner's accounts.
      t.references :to_account, foreign_key: {to_table: :accounts, on_delete: :nullify}
      t.references :category, foreign_key: {to_table: :accounts, on_delete: :nullify}
      t.string :kind, null: false
      t.string :name, null: false
      # What leaves each time. Less than zero is money coming in.
      t.bigint :minor_units, null: false, default: 0
      # What arrives, if it changes currency.
      t.bigint :arriving_minor_units
      t.integer :times, null: false, default: 1
      t.boolean :paid, null: false, default: false
      t.date :due_on
      # Which RegularPayments it's one of.
      t.string :regular_key
      t.timestamps
    end
  end
end
