# One side of a movement: an amount arriving in an account, or leaving it if it's negative. Entries are replaced rather
# than changed, and only through their movement, which checks that they cancel out.
class Entry < ApplicationRecord
  belongs_to :movement
  belongs_to :account

  attr_readonly :movement_id, :account_id, :minor_units, :currency

  def money = Money.new(minor_units:, currency:)
end
