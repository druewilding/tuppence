require "test_helper"

class DatabaseTest < ActiveSupport::TestCase
  test "SQLite keeps foreign keys and uses write-ahead logging" do
    connection = ActiveRecord::Base.connection

    assert_equal 1, connection.select_value("PRAGMA foreign_keys")
    assert_equal "wal", connection.select_value("PRAGMA journal_mode")
  end
end
