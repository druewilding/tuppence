# Money that builds up for something, such as a holiday or presents, until the owner wants to use it. It's only a label on money that's in
# their accounts already, so it never touches the ledger. It can have some in several accounts, and in several currencies, which are
# never added together.
#
# It can have a goal, in one currency, and BucketProgress says how far along it is.
#
# Nothing comes out by itself: the owner takes money out when they spend it, and then it's spare. BucketMoney adds up what's in it.
class Bucket < ApplicationRecord
  EMOJI = "🪣"

  belongs_to :user
  has_many :amounts, class_name: "BucketAmount", dependent: :delete_all
  has_many :entries, class_name: "BucketEntry", dependent: :delete_all
  has_many :plan_lines

  normalizes :name, with: ->(name) { name.squish }
  normalizes :emoji, with: ->(emoji) { emoji.squish.presence }

  validates :name, presence: true, length: {maximum: 60}, uniqueness: {scope: :user_id, case_sensitive: false, message: "is already used by another bucket"}
  validates :emoji, format: {with: Account::ONE_EMOJI, message: "needs to be one emoji"}, allow_nil: true
  validate :goal_makes_sense, if: -> { goal && (goal_minor_units_changed? || goal_currency_changed?) }

  # The plan that's going has nothing to put in it any more. Earlier ones keep their lines, as that's what happened.
  before_destroy -> { plan_lines.where(plan: user.plans.current).destroy_all }, prepend: true

  # The one to show, as every bucket has one.
  def shown_emoji = emoji || EMOJI

  # How much the owner would like to have in it, or nil.
  def goal = goal_minor_units && Money.new(minor_units: goal_minor_units, currency: goal_currency)

  def goal=(money)
    self.goal_minor_units = money&.minor_units
    self.goal_currency = money&.currency
  end

  # What each new plan puts in from an account, for each month.
  def monthly(account)
    amount = amounts.find { |some| some.account_id == account.id }
    Money.new(minor_units: amount&.minor_units || 0, currency: account.currency)
  end

  private

  def goal_makes_sense
    return errors.add(:goal, "needs to be more than zero") unless goal.positive?
    return errors.add(:goal, "is too much") if goal_minor_units > PlanLine::MOST

    # Or nothing could ever count towards it. One that an undo brings back was fine before, and its account may have been closed since.
    errors.add(:goal, "needs an open account in #{goal_currency}") if goal_currency_changed? && validation_context != :undo && !user.accounts.money.active.exists?(currency: goal_currency)
  end
end
