# An account that a plan is for.
class PlanAccount < ApplicationRecord
  belongs_to :plan
  belongs_to :account
end
