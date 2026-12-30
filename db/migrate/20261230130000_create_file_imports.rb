# Files of payments that the owner downloads from their bank, for banks that Tuppence can't connect to.
class CreateFileImports < ActiveRecord::Migration[8.1]
  def change
    create_table :file_imports do |t|
      t.references :user, null: false, foreign_key: true
      t.references :account, foreign_key: {on_delete: :cascade}
      # Recognises the account at the bank, without saying its number.
      t.string :fingerprint, null: false
      # Only until they're in the ledger.
      t.json :payments, null: false, default: []
      t.date :first_on, null: false
      t.date :last_on, null: false
      t.bigint :opening_minor_units, null: false
      t.bigint :closing_minor_units, null: false
      t.json :gaps, null: false, default: []
      t.integer :added
      t.datetime :imported_at
      t.timestamps
      t.index [:user_id, :fingerprint]
    end
  end
end
