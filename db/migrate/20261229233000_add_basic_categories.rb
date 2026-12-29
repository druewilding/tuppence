# Gives an owner who's already here the categories that new ones start with. The names are written out again so that
# changing the starter set later doesn't change what this does.
class AddBasicCategories < ActiveRecord::Migration[8.1]
  NAMES = {
    "spending" => ["Uncategorised spending", "Groceries", "Eating out", "Home and bills", "Transport", "Shopping", "Health", "Fun", "Presents"],
    "income" => ["Uncategorised income", "Salary", "Interest", "Gifts"]
  }.freeze

  def up
    NAMES.each do |kind, names|
      names.each do |name|
        # Whoever has added money already has the uncategorised ones.
        execute <<~SQL
          INSERT OR IGNORE INTO accounts (user_id, kind, name, created_at, updated_at)
          SELECT id, #{quote(kind)}, #{quote(name)}, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM users
        SQL
      end
    end
  end

  # They may be in use by now, and do no harm.
  def down
  end
end
