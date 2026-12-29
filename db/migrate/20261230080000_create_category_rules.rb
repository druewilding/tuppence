# The owner's own rules for sorting payments into categories, such as "anything from this shop is Groceries".
class CreateCategoryRules < ActiveRecord::Migration[8.1]
  def up
    create_table :category_rules do |t|
      t.references :user, null: false, foreign_key: true
      t.references :category, null: false, foreign_key: {to_table: :accounts, on_delete: :cascade}
      t.string :words, null: false
      t.string :currency
      t.bigint :at_least_minor_units
      t.bigint :at_most_minor_units
      t.timestamps
      t.check_constraint "(currency IS NULL) = (at_least_minor_units IS NULL AND at_most_minor_units IS NULL)", name: "category_rules_currency"
    end

    # In SQL, because Rails would copy the whole table to add the foreign key, and dropping the old copy would take
    # every movement's entries with it.
    execute "ALTER TABLE movements ADD COLUMN category_rule_id integer REFERENCES category_rules(id) ON DELETE SET NULL"
    add_index :movements, :category_rule_id

    # The owner took it out of the category that a rule had put it in, and doesn't want it in another.
    add_column :movements, :kept_from_rules, :boolean, null: false, default: false
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
