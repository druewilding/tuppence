# Something the owner expects to pay from one account, or wants to put aside in it. A line can be paid several times, such as
# pocket money each Friday, and it can go to another account in the plan, even in another currency.
class PlanLine < ApplicationRecord
  # In the order they're shown.
  KINDS = {
    "bill" => "Regular payments",
    "transfer" => "Moving money",
    "other" => "Other things",
    "category" => "Everyday spending",
    "bucket" => "Buckets",
    "savings" => "Putting aside",
    "unexpected" => "Putting aside",
    "buffer" => "Putting aside"
  }.freeze
  MOST = 10**(Money::MOST_DIGITS + 2)

  belongs_to :plan
  belongs_to :account
  belongs_to :to_account, class_name: "Account", optional: true
  belongs_to :category, class_name: "Account", optional: true
  # What added it, if an AI app did and the owner hasn't changed it since.
  belongs_to :plan_change, optional: true
  # What it puts money in. That's there as soon as the line is, and stays there after payday.
  belongs_to :bucket, optional: true
  has_one :bucket_entry
  # A plan that's over has done its part, so what it put in stays there, as when the whole plan is deleted.
  before_destroy -> { plan.over? ? bucket_entry&.update!(plan_line: nil) : bucket_entry&.destroy! }

  normalizes :name, with: ->(name) { name.squish }

  validates :kind, inclusion: {in: KINDS.keys}
  validates :name, presence: true, length: {maximum: 200}
  validates :times, numericality: {only_integer: true, in: 1..31}
  validates :minor_units, :arriving_minor_units, numericality: {in: -MOST..MOST}, allow_nil: true
  validate :amounts_make_sense, :accounts_are_in_the_plan
  validates :minor_units, numericality: {greater_than_or_equal_to: 0, message: "can't be less than zero"}, if: -> { kind == "bucket" }

  # There's nothing to wait for, so it can't be ticked off.
  before_validation -> { self.paid = false }, if: -> { kind == "bucket" }
  after_save :put_in_bucket, if: -> { bucket_id && !plan.over? }

  # Nothing typed is once.
  def times=(number)
    super(number.presence || 1)
  end

  def money = Money.new(minor_units:, currency: account.currency)

  # All the times it's paid.
  def total = Money.new(minor_units: minor_units * times, currency: account.currency)

  # What reaches the other account each time, and all the times together.
  def arriving_money = Money.new(minor_units: exchange? ? arriving_minor_units.to_i : minor_units, currency: to_account.currency)

  def arriving_total = arriving_money.with(minor_units: arriving_money.minor_units * times)

  # How payments count towards it. "each" is done once it's been paid as many times as it's for, whatever that cost. "whole"
  # is moved a bit at a time, such as a transfer or savings, and done once it has all gone. "pot" is an amount to spend from, so
  # there can always be more.
  def way
    return "pot" if %w[category bucket unexpected buffer].include?(kind)

    (kind == "savings" || (key.to_s.start_with?("to:") && !repeats)) ? "whole" : "each"
  end

  # What RegularPayments calls the payments it's for, if Tuppence knows.
  def key = to_account_id ? "to:#{to_account_id}" : regular_key

  def exchange? = !!(account && to_account && account.currency != to_account.currency)

  # Whether its money changes currency on the way, even if the account it goes to has been taken out of the plan since.
  def changes_currency? = exchange? || (to_account_id.nil? && !arriving_minor_units.nil?)

  # As text, for a form. It keeps what was typed until it's saved, even if it doesn't make sense.
  def amount = @amount || money.to_plain_s

  def amount=(text)
    @amount = text.to_s
  end

  def arriving = @arriving || (arriving_minor_units && Money.new(minor_units: arriving_minor_units, currency: to_account.currency).to_plain_s if exchange?)

  def arriving=(text)
    @arriving = text.to_s
  end

  # What it costs for each one that arrives, once both amounts are known.
  def price = (ExchangePrice.new(money, arriving_total) if exchange? && minor_units.positive? && arriving_minor_units.to_i.positive? && times == 1)

  # What would arrive can't be seen while its account is out of the plan, so it's out of date once the amount that's sent is
  # changed. Nothing is the safe thing to expect until the owner says.
  before_save { self.arriving_minor_units = 0 if changes_currency? && to_account_id.nil? && minor_units_changed? && !arriving_minor_units_changed? }
  after_save { @amount = @arriving = nil }

  private

  # If this account has only just joined the plan, the plan may have put some in from there already.
  def put_in_bucket
    entry = BucketEntry.find_by(plan_line: self) || BucketEntry.find_or_initialize_by(plan:, bucket:, account:, plan_line: nil)
    return entry.destroy! if minor_units.zero?

    entry.update!(plan_line: self, minor_units: total.minor_units, name: "From your plan", made_on: plan.starts_on)
  end

  def amounts_make_sense
    self.minor_units = read(:amount, @amount, account) || minor_units if @amount && account
    self.arriving_minor_units = read(:arriving, @arriving, to_account) || arriving_minor_units if @arriving && exchange?
  end

  # Empty is the same as nothing.
  def read(field, text, account)
    typed = Money.parse(text.presence || "0", account.currency)
    errors.add(field, "doesn't look like an amount. Try something like 1234.50") unless typed
    typed&.minor_units
  end

  def accounts_are_in_the_plan
    ids = plan.accounts.map(&:id)
    errors.add(:account_id, "needs choosing") unless ids.include?(account_id)
    errors.add(:to_account_id, "needs to be another account in the plan") if to_account_id_changed? && to_account_id && (to_account_id == account_id || !ids.include?(to_account_id))
  end
end
