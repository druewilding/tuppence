# Lets a rule be for a type of shop, such as restaurants, instead of some words. Its words are then empty.
class AddShopTypeToCategoryRules < ActiveRecord::Migration[8.1]
  def up
    # Only adds a column, so SQLite doesn't have to make the table again.
    add_column :category_rules, :shop_type, :string
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
