# Brings an owner who's already here up to date with the categories that new ones start with. "Home and bills" becomes
# two, unless it's been used, as only the owner knows what belongs where. The names are written out again so that changing
# the starter set later doesn't change what this does.
class AddMoreCategories < ActiveRecord::Migration[8.1]
  NEW = ["Travel", "Crafts", "Cash"].freeze

  EMOJI = {
    "spending" => {
      "Groceries" => "🛒", "Eating out" => "🍽️", "Home and bills" => "🏠", "Home" => "🏠", "Bills" => "🧾", "Transport" => "🚌",
      "Travel" => "🧳", "Shopping" => "🛍️", "Crafts" => "🧶", "Health" => "💊", "Fun" => "🎉", "Presents" => "🎁", "Cash" => "💵"
    },
    "income" => {"Salary" => "💼", "Interest" => "📈", "Gifts" => "💝"}
  }.freeze

  def up
    select_values("SELECT id FROM users").each do |user_id|
      split_home_and_bills(user_id)
      NEW.each { |name| add(user_id, name) }
    end

    EMOJI.each do |kind, names|
      names.each do |name, emoji|
        execute "UPDATE accounts SET emoji = #{quote(emoji)} WHERE emoji IS NULL AND kind = #{quote(kind)} AND name = #{quote(name)} COLLATE NOCASE"
      end
    end
  end

  # They may be in use by now, and do no harm.
  def down
  end

  private

  def split_home_and_bills(user_id)
    id = select_value("SELECT id FROM accounts WHERE user_id = #{user_id.to_i} AND kind = 'spending' AND name = 'Home and bills'")
    return if id.nil? || select_value("SELECT 1 FROM entries WHERE account_id = #{id.to_i} LIMIT 1")

    execute "DELETE FROM accounts WHERE id = #{id.to_i}"
    ["Home", "Bills"].each { |name| add(user_id, name) }
  end

  # Unless the owner has already made their own.
  def add(user_id, name)
    execute <<~SQL
      INSERT INTO accounts (user_id, kind, name, created_at, updated_at)
      SELECT #{user_id.to_i}, 'spending', #{quote(name)}, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      WHERE NOT EXISTS (SELECT 1 FROM accounts WHERE user_id = #{user_id.to_i} AND kind = 'spending' AND name = #{quote(name)} COLLATE NOCASE)
    SQL
  end
end
