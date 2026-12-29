# What AI apps have done to the owner's rules, so that the owner can see it and undo it.
class CreateRuleChanges < ActiveRecord::Migration[8.1]
  def up
    create_table :rule_changes do |t|
      t.references :user, null: false, foreign_key: true
      t.string :app_name, null: false
      t.string :kind, null: false
      t.json :rules, null: false
      t.datetime :undone_at
      t.datetime :created_at, null: false
    end

    # In SQL, because Rails would copy the whole table to add the foreign key, and dropping the old copy would make every
    # payment forget which rule sorted it.
    execute "ALTER TABLE category_rules ADD COLUMN rule_change_id integer REFERENCES rule_changes(id) ON DELETE SET NULL"
    add_index :category_rules, :rule_change_id
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
