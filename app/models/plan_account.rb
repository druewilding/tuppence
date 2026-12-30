# An account that a plan is for.
class PlanAccount < ApplicationRecord
  belongs_to :plan
  belongs_to :account

  # Payments from before this day aren't for the plan. An account that joins later has a later one (Plan#add_account).
  before_create { self.account_opened_on ||= account.opened_on }
end
