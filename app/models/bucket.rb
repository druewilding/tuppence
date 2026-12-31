# Money that builds up for something, such as presents or a tattoo, for as long as it takes. It's only a label on money that's in
# the owner's accounts already, so it never touches the ledger. It can have some in several accounts, and in several currencies,
# which are never added together.
#
# What's in it is what was put in (BucketEntry), without the payments in its category since then. BucketMoney works that out.
class Bucket < ApplicationRecord
  EMOJI = "🪣"

  belongs_to :user
  belongs_to :category, class_name: "Account", optional: true
  has_many :amounts, class_name: "BucketAmount", dependent: :delete_all
  has_many :entries, class_name: "BucketEntry", dependent: :delete_all
  has_many :plan_lines

  normalizes :name, with: ->(name) { name.squish }
  normalizes :emoji, with: ->(emoji) { emoji.squish.presence }

  validates :name, presence: true, length: {maximum: 60}, uniqueness: {scope: :user_id, case_sensitive: false, message: "is already used by another bucket"}
  validates :emoji, format: {with: Account::ONE_EMOJI, message: "needs to be one emoji"}, allow_nil: true
  validates :category_id, uniqueness: {message: "already has a bucket"}, allow_nil: true
  validate :category_is_the_owners

  before_validation :start_counting, on: :create
  # The plan that's going has nothing to put in it any more. Earlier ones keep their lines, as that's what happened.
  before_destroy -> { plan_lines.where(plan: user.plans.current).destroy_all }, prepend: true

  # The one to show, as every bucket has one.
  def shown_emoji = emoji || category&.category_emoji || EMOJI

  # What each new plan puts in from an account, for each month.
  def monthly(account)
    amount = amounts.find { |some| some.account_id == account.id }
    Money.new(minor_units: amount&.minor_units || 0, currency: account.currency)
  end

  # The payments that come out of it. Any that were here before it was, or before its category was chosen, had already left the
  # money that was put in.
  def movements
    return Movement.none unless category_id

    Movement.where(id: Entry.where(account_id: category_id).select(:movement_id), user_id:)
      .where("movements.date > :day OR (movements.date = :day AND movements.created_at > :moment)", day: counts_from, moment: counts_since)
  end

  # Changes its details. Payments that have come out of it stay out, whatever its category is from now on.
  def change(details)
    transaction do
      reload(lock: true)
      assign_attributes(details)
      next false unless valid?

      if category_id_changed?
        typed = category_id
        restore_attributes(["category_id"])
        settle
        self.category_id = typed
        start_counting
      end
      save!
      true
    end
  end

  # Its category is about to go, but what was spent there stays spent.
  def forget_category
    settle
    start_counting
    update!(category: nil)
  end

  private

  def start_counting
    self.counts_from = Date.current
    self.counts_since = Time.current
  end

  # Writes down what the payments have taken out so far, for each account.
  def settle
    return unless category

    BucketMoney.spending(self).each do |account_id, minor_units|
      entries.create!(account_id:, minor_units:, name: "Payments in #{category.name}", made_on: Date.current) unless minor_units.zero?
    end
  end

  def category_is_the_owners
    return unless category_id

    errors.add(:category_id, "isn't here any more, so choose another one") unless category&.kind == "spending" && category.user_id == user_id && !category.uncategorised?
  end
end
