# An account that a plan is for.
class PlanAccount < ApplicationRecord
  belongs_to :plan
  belongs_to :account

  # If the account's newer than the plan, everything from before the plan came with it, so none of that is for the plan.
  before_create { self.account_opened_on = (account.created_at > plan.created_at) ? [account.opened_on, plan.starts_on].max : account.opened_on }
end
