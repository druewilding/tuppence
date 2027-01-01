# What AI apps have done to single payments and transfers, so that the owner can see it and undo it.
class LetAiAppsSortPaymentsAndTransfers < ActiveRecord::Migration[8.1]
  def up
    %i[sorting_changes transfer_changes].each do |table|
      create_table table do |t|
        t.references :user, null: false, foreign_key: true
        t.references :connected_app, foreign_key: {on_delete: :nullify}
        t.string :app_name, null: false
        t.json :items, null: false
        t.datetime :undone_at
        t.datetime :created_at, null: false
      end
    end

    # Not add_reference, as Rails would make transfer_rules again to add the foreign key. Dropping the old table would take every transfer's rule
    # away from it, as foreign keys can't be turned off inside a transaction.
    execute "ALTER TABLE transfer_rules ADD COLUMN transfer_change_id integer CONSTRAINT fk_transfer_rules_transfer_change REFERENCES transfer_changes (id) ON DELETE SET NULL"
    add_index :transfer_rules, :transfer_change_id
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
