# Money that the owner has spent, or is about to, but that hasn't left their account yet.
class CreateExpectedPayments < ActiveRecord::Migration[8.1]
  def change
    create_table :expected_payments do |t|
      t.references :user, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: {on_delete: :cascade}
      t.references :category, foreign_key: {to_table: :accounts, on_delete: :nullify}
      # The payment it turned out to be. If that's deleted, it waits again.
      t.references :movement, index: {unique: true}, foreign_key: {on_delete: :nullify}
      t.references :connected_app, foreign_key: {on_delete: :nullify}
      t.string :name, null: false
      t.bigint :minor_units, null: false
      t.date :paid_on, null: false
      t.string :made_by
      t.boolean :sorted_it, null: false, default: false
      t.json :not_these, null: false, default: []
      t.datetime :ticked_at
      t.string :ticked_by
      t.datetime :removed_at
      t.string :removed_by
      t.timestamps
      t.check_constraint "minor_units > 0", name: "expected_payments_minor_units"
    end
  end
end
