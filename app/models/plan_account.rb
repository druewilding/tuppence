# An account that a plan is for.
class PlanAccount < ApplicationRecord
  belongs_to :plan
  belongs_to :account

  before_create { self.account_opened_on = account.opened_on }
end
