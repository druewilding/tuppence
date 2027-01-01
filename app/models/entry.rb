# One side of a movement: an amount arriving in an account, or leaving it if it's negative. Entries are replaced rather
# than changed, and only through their movement, which checks that they cancel out.
class Entry < ApplicationRecord
  belongs_to :movement
  belongs_to :account

  # The day it counts from, as SQL for entries joined to their movement. A transfer has the day it left, but the bank it
  # went to only counts it from the day it arrived.
  #
  # The "+" keeps SQLite from looking through everything in the account for each transfer, instead of using the movement.
  # With thousands of transfers, that took several seconds.
  COUNTS_FROM = Arel.sql(<<~SQL.squish)
    CASE movements.kind WHEN 'transfer' THEN COALESCE(
      (SELECT MIN(date) FROM bank_transactions WHERE movement_id = movements.id AND +account_id = entries.account_id),
      movements.date) ELSE movements.date END
  SQL

  attr_readonly :movement_id, :account_id, :minor_units, :currency

  def money = Money.new(minor_units:, currency:)
end
