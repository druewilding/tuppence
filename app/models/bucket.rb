# Money that builds up for something, such as a holiday or presents, until the owner wants to use it. It's only a label on money that's in
# their accounts already, so it never touches the ledger. It can have some in several accounts, and in several currencies, which are
# never added together.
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

  # The plan that's going has nothing to put in it any more. Earlier ones keep their lines, as that's what happened.
  before_destroy -> { plan_lines.where(plan: user.plans.current).destroy_all }, prepend: true

  # The one to show, as every bucket has one.
  def shown_emoji = emoji || EMOJI

  # What each new plan puts in from an account, for each month.
  def monthly(account)
    amount = amounts.find { |some| some.account_id == account.id }
    Money.new(minor_units: amount&.minor_units || 0, currency: account.currency)
  end
end
