# Money that the owner has spent, or is about to, but that hasn't left their account yet. It's kept back from what's safe to
# spend until the payment arrives, which ExpectedPaymentFinder looks for. It never touches the ledger, apart from putting that
# payment in the category the owner said, and giving it their note.
class ExpectedPayment < ApplicationRecord
  include Noted

  # How long to show ones that are done with, in days, so that the owner can put a mistake right.
  RECENT = 30
  # When a payment has taken so long that something may be wrong, in days.
  LONG = 14

  # Where the owner usually pays from: how far back to look, in days, how many payments it takes to say, and how much of them
  # have to be from the same account.
  USUAL_DAYS = 90
  USUAL_LEAST = 3
  USUAL_SHARE = 0.75

  belongs_to :user
  belongs_to :account
  belongs_to :category, class_name: "Account", optional: true
  belongs_to :movement, optional: true
  # The app that made it, as long as it's connected. `made_by` keeps its name.
  belongs_to :connected_app, optional: true

  scope :waiting, -> { where(movement_id: nil, removed_at: nil) }
  scope :arrived, -> { where.not(movement_id: nil) }
  scope :arrived_lately, ->(days = RECENT) { arrived.where(ticked_at: days.days.ago..).order(ticked_at: :desc, id: :desc) }
  scope :removed_lately, -> { where(movement_id: nil, removed_at: RECENT.days.ago..).order(removed_at: :desc, id: :desc) }
  scope :oldest_first, -> { order(:paid_on, :id) }

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: {maximum: 200}
  validates :note, length: {maximum: Noted::LONGEST, message: "is too long. Keep it to #{Noted::LONGEST} characters"}
  validates :paid_on, presence: true
  validates :paid_on, comparison: {greater_than: -> { 1.year.ago.to_date }, less_than: -> { 1.year.from_now.to_date }, message: "needs to be within a year"}, allow_nil: true, if: :paid_on_changed?
  validate :account_is_the_owners, :category_is_the_owners, :amount_makes_sense

  # What's kept back in each account, by its id.
  def self.totals(expected_payments)
    expected_payments.group_by(&:account_id).transform_values { |some| some.map(&:money).reduce(:+) }
  end

  # Which of these accounts the owner nearly always pays for this category from, or for anything if there isn't one. Nil if it
  # varies, or there's too little to go by.
  def self.usual_account(accounts, category: nil)
    return if accounts.empty?

    movements = Movement.where(kind: "spending", date: USUAL_DAYS.days.ago.to_date..)
    movements = movements.where(id: Entry.where(account: category).select(:movement_id)) if category
    counts = Entry.where(account: accounts, movement: movements).group(:account_id).count
    id, most = counts.max_by(&:last)
    accounts.find { |account| account.id == id } if id && counts.values.sum >= USUAL_LEAST && most >= counts.values.sum * USUAL_SHARE
  end

  def money = Money.new(minor_units:, currency: account.currency)

  # As text, for a form. It keeps what was typed until it's saved, even if it doesn't make sense.
  def amount = @amount || (money.to_plain_s if minor_units && account)

  def amount=(text)
    @amount = text.to_s
  end

  after_save { @amount = nil }

  def waiting? = movement_id.nil? && removed_at.nil?

  def long? = waiting? && paid_on < LONG.days.ago.to_date

  # The first day its payment could have. The owner may be a day out, and may pay before they meant to.
  def look_from = [paid_on, (created_at || Time.current).to_date].min - 1

  # The payment has arrived, so its money doesn't need keeping back. Gives false, and changes nothing, if either has been
  # used for something else by now. `by` is the name of the AI app, if one said so.
  def tick_off(payment, by: nil)
    transaction do
      reload(lock: true)
      next false unless waiting? && ExpectedPaymentFinder.new(user).could_be?(self, payment)

      update!(movement: payment, ticked_at: Time.current, ticked_by: by, sorted_it: sort(payment), payment_note_before: give_note(payment))
      true
    end
  end

  # That wasn't it after all, so it waits again. If it's `for_good`, it never takes that payment again.
  def untick(for_good: true)
    transaction do
      reload(lock: true)
      next false unless movement

      payment = movement
      put_back(payment) if sorted_it
      take_note_back(payment)
      update!(movement: nil, ticked_at: nil, ticked_by: nil, sorted_it: false, payment_note_before: nil, not_these: for_good ? not_these | [payment.id] : not_these)
      true
    end
  end

  # Whether its note is still the only one on its payment, if that has arrived.
  def note_together? = movement.nil? || (payment_note_before.nil? && movement.note == note)

  # Changes the note here, and on the payment if it has arrived. Only if they're still together.
  def rewrite_note(note)
    transaction do
      update!(note:)
      movement&.update!(note:)
    end
  end

  # It isn't going to be paid. It can be put back.
  def remove(by: nil)
    with_lock { waiting? && update!(removed_at: Time.current, removed_by: by) }
  end

  def restore
    update!(removed_at: nil, removed_by: nil)
  end

  private

  # The owner said what this was, which they know better than a rule. If they've sorted the payment itself, or said it has no
  # category, that wins.
  def sort(payment)
    return false if category.nil? || payment.category == category
    return false unless Movement.not_sorted_by_owner(user).exists?(id: payment.id, kept_from_rules: false)

    move(payment, to: category)
  end

  def put_back(payment)
    return unless category && payment.category == category

    move(payment, to: user.ledger_account("spending"))
    # The rules could sort it before, or it wouldn't have been moved.
    payment.update!(kept_from_rules: false)
    CategorySorter.new(user, only: payment).call
  end

  # Adds what the owner wrote here to the payment, and gives the note that it had.
  def give_note(payment)
    payment.reload
    payment.note.tap { |before| payment.update!(note: Movement.both_notes(before, note)) if note }
  end

  # If the owner has changed it since, it stays as it is. This one still has its own.
  def take_note_back(payment)
    payment.reload
    payment.update!(note: payment_note_before) if note && payment.note == Movement.both_notes(payment_note_before, note)
  end

  def move(payment, to:)
    entry = payment.money_entries.sole
    payment.record(description: payment.description, date: payment.date, from: entry.account, to:, amount: entry.money.abs)
  end

  def account_is_the_owners
    return errors.add(:account_id, "needs choosing") unless account&.money? && account.user_id == user_id

    errors.add(:account_id, "is closed") if account.closed? && account_id_changed?
  end

  def category_is_the_owners
    return unless category_id || category

    errors.add(:category_id, "isn't here any more, so choose another one") unless category&.kind == "spending" && category.user_id == user_id && !category.uncategorised?
  end

  def amount_makes_sense
    if @amount && account&.currency
      return errors.add(:amount, "can't be blank") if @amount.blank?

      typed = Money.parse(@amount, account.currency)
      return errors.add(:amount, "doesn't look like an amount. Try something like 1234.50") unless typed

      self.minor_units = typed.minor_units
    end
    return if account.nil? && @amount.present?
    return errors.add(:amount, "can't be blank") unless minor_units

    errors.add(:amount, "needs to be more than zero") unless minor_units.positive?
    errors.add(:amount, "is too much") if minor_units > PlanLine::MOST
  end
end
