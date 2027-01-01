# Money that was put in a bucket, or taken out if it's less than zero, in one account. `name` says why. One that a plan made
# has that `plan`, and its `plan_line` while the account is in the plan. PlanLine keeps those in step.
class BucketEntry < ApplicationRecord
  belongs_to :bucket
  belongs_to :account
  belongs_to :plan, optional: true
  belongs_to :plan_line, optional: true
  # If an AI app did it.
  belongs_to :bucket_change, optional: true

  validates :name, presence: true

  def money = Money.new(minor_units:, currency: account.currency)
end
