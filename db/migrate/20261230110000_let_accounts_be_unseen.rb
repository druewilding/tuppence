# Lets the ledger have accounts that Tuppence can't see, which have no currency, like categories.
#
# SQLite can't change a check on a table, so the table has to be made again. Dropping the old one would delete every
# entry in the ledger, and more, unless foreign keys are off, and they can't be turned off inside a transaction. So this
# follows https://www.sqlite.org/lang_altertable.html#otheralter, and undoes everything if anything isn't as it was.
class LetAccountsBeUnseen < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  BEFORE = "'opening', 'exchange')) = (currency IS NULL)"
  AFTER = "'opening', 'exchange', 'unseen')) = (currency IS NULL)"

  def up
    execute "PRAGMA foreign_keys = OFF"
    raise "Foreign keys are still on, so I haven't touched anything" unless select_value("PRAGMA foreign_keys").to_i.zero?

    transaction do
      before = everything
      make_accounts_again
      raise "Something went missing, so I've put it all back" if everything != before
      raise "Something points to an account that isn't there, so I've put it all back" if select_all("PRAGMA foreign_key_check").any?
    end
  ensure
    execute "PRAGMA foreign_keys = ON"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def make_accounts_again
    table = select_value("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'accounts'")
    indexes = select_values("SELECT sql FROM sqlite_master WHERE type = 'index' AND tbl_name = 'accounts' AND sql IS NOT NULL")
    last_id = select_value("SELECT seq FROM sqlite_sequence WHERE name = 'accounts'")
    raise "The accounts table isn't as I expected" unless table.scan(BEFORE).one? && table.start_with?('CREATE TABLE "accounts"')

    execute table.sub('CREATE TABLE "accounts"', 'CREATE TABLE "new_accounts"').sub(BEFORE, AFTER)
    execute "INSERT INTO new_accounts SELECT * FROM accounts"
    execute "DROP TABLE accounts"
    execute "ALTER TABLE new_accounts RENAME TO accounts"
    indexes.each { |index| execute index }
    # So that the ids of accounts that have gone are never used again.
    execute "UPDATE sqlite_sequence SET seq = #{last_id.to_i} WHERE name = 'accounts'" if last_id
  end

  # Every account, and how many rows each table has.
  def everything
    [select_rows("SELECT * FROM accounts ORDER BY id"), tables.sort.index_with { |table| select_value("SELECT COUNT(*) FROM #{quote_table_name(table)}") }]
  end
end
