# What each new plan puts in a bucket from one account, for each month it lasts.
class BucketAmount < ApplicationRecord
  belongs_to :bucket
  belongs_to :account

  def money = Money.new(minor_units:, currency: account.currency)
end
