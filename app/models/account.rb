# Somewhere money can be. Most are the owner's own, such as a current account, and have one currency for good.
#
# The rest are the ledger's side of things: where spending goes and income comes from. The owner doesn't see those as
# accounts. Always go through the `money` scope to show or find one of the owner's.
#
# Categories are on the ledger's side too: Groceries is somewhere spending goes. They have no currency, so they're shared
# by all of the owner's accounts.
#
# So are accounts that Tuppence can't see, such as someone else's. Payments are sorted into them just like a category, by
# the owner or their rules, but then they're transfers rather than spending or income.
class Account < ApplicationRecord
  MONEY_KINDS = {
    "current" => "Current account",
    "savings" => "Savings",
    "cash" => "Cash",
    "credit_card" => "Credit card",
    "loan" => "Loan"
  }.freeze

  LEDGER_KINDS = {
    "spending" => "Uncategorised spending",
    "income" => "Uncategorised income",
    # Where the money in an account came from, before Tuppence knew about it.
    "opening" => "Starting balances",
    # Money changing currency passes through here, so that each currency still cancels out.
    "exchange" => "Currency exchange"
  }.freeze

  CATEGORY_KINDS = %w[spending income].freeze
  # Everything that payments can be sorted into.
  SORTED_KINDS = [*CATEGORY_KINDS, "unseen"].freeze

  # What a new owner starts with. They can rename or remove any of these.
  BASIC_CATEGORIES = {
    "spending" => {
      "Groceries" => "🛒", "Eating out" => "🍽️", "Home" => "🏠", "Bills" => "🧾", "Transport" => "🚌", "Travel" => "🧳",
      "Shopping" => "🛍️", "Crafts" => "🧶", "Health" => "💊", "Fun" => "🎉", "Presents" => "🎁", "Cash" => "💵"
    },
    "income" => {"Salary" => "💼", "Interest" => "📈", "Gifts" => "💝"}
  }.freeze

  # For categories that the owner hasn't chosen one for, and for money without a category.
  ANY_EMOJI = "🏷️"
  UNCATEGORISED_EMOJI = "🤔"
  UNSEEN_EMOJI = "↔️"
  # For the owner's own accounts, until they choose one.
  MONEY_EMOJI = {"current" => "🏡", "savings" => "🐷", "cash" => "👛", "credit_card" => "💳", "loan" => "🏦"}.freeze

  # Exactly one, which can be made of several characters, as flags and skin tones are.
  ONE_EMOJI = /\A(?=.*(?:\p{Extended_Pictographic}|[\u{1F1E6}-\u{1F1FF}]{2}))\X\z/

  # What came from an account that Tuppence can't see, and what went to it, in one currency.
  Flow = Data.define(:came, :went)

  EARLIEST = Date.new(1900)

  belongs_to :user
  has_many :entries
  has_many :movements, through: :entries
  # Where its payments come from, if the owner connected their bank, and what the bank said about each.
  has_one :bank_account
  has_many :bank_transactions
  # Files of its payments, if its bank can't be connected.
  has_many :file_imports

  scope :money, -> { where(kind: MONEY_KINDS.keys) }
  # Where all spending goes and income comes from, whether or not the owner has chosen a category.
  scope :any_category, -> { where(kind: CATEGORY_KINDS) }
  scope :categories, -> { any_category.where.not([:kind, :name] => LEDGER_KINDS.slice(*CATEGORY_KINDS).to_a) }
  scope :unseen, -> { where(kind: "unseen") }
  scope :active, -> { where(closed_on: nil) }
  scope :closed, -> { where.not(closed_on: nil) }
  scope :starred, -> { where(starred: true) }
  # The order that accounts are always listed in.
  scope :starred_first, -> { order(starred: :desc, name: :asc) }

  attr_readonly :currency
  normalizes :name, with: ->(name) { name.squish }
  normalizes :emoji, with: ->(emoji) { emoji.squish.presence }

  validates :kind, inclusion: {in: MONEY_KINDS.keys + LEDGER_KINDS.keys + ["unseen"]}
  validates :name, presence: true, length: {maximum: 60}
  validates :name, if: :category?, uniqueness: {scope: [:user_id, :kind], case_sensitive: false, message: "is already used by another category"}
  validates :name, if: :unseen?, uniqueness: {scope: [:user_id, :kind], case_sensitive: false, message: "is already used by another account like this"}
  validates :emoji, format: {with: ONE_EMOJI, message: "needs to be one emoji"}, allow_nil: true
  with_options if: :money? do
    validates :name, uniqueness: {scope: :user_id, case_sensitive: false, conditions: -> { money }, message: "is already used by another account"}
    validates :currency, inclusion: {in: Money::DECIMAL_PLACES.keys, message: "needs choosing"}
    validates :opened_on, presence: true
    validates :opened_on, comparison: {less_than_or_equal_to: -> { Date.current }, message: "can't be in the future"}, allow_nil: true
    validates :opened_on, comparison: {greater_than_or_equal_to: EARLIEST, message: "is too long ago"}, allow_nil: true
    validate :opens_before_its_movements
    validate :starting_balance_is_an_amount
  end
  after_save :record_starting_balance, if: -> { money? && (@starting_balance || saved_change_to_opened_on?) }

  # The balance of each of these accounts, by id.
  def self.balances(accounts)
    sums = Entry.where(account: accounts).group(:account_id).sum(:minor_units)
    accounts.to_h { |account| [account.id, Money.new(minor_units: sums.fetch(account.id, 0), currency: account.currency)] }
  end

  def money? = MONEY_KINDS.key?(kind)

  def kind_name = MONEY_KINDS[kind]

  def money_emoji = emoji || MONEY_EMOJI.fetch(kind)

  def category? = CATEGORY_KINDS.include?(kind)

  # One that Tuppence can't see.
  def unseen? = kind == "unseen"

  # Whether payments can be sorted into it.
  def sorted_into? = SORTED_KINDS.include?(kind)

  # The one for money without a category, which can't be renamed or removed.
  def uncategorised? = category? && name_in_database == LEDGER_KINDS[kind]

  # The one to show, since every category has one.
  def category_emoji
    return UNCATEGORISED_EMOJI if uncategorised?

    emoji || (unseen? ? UNSEEN_EMOJI : ANY_EMOJI)
  end

  def closed? = closed_on.present?

  # When Tuppence last asked its bank, or was given its newest file. Nil if the owner adds its payments by hand.
  def checked_on = bank_account&.last_fetched_at&.to_date || FileImport.newest(file_imports.select(&:imported?))&.imported_at&.to_date

  def balance = self.class.balances([self]).fetch(id)

  # What was in it at the end of a day, as its bank would say. What was in it to begin with was there the day before too.
  def balance_on(day)
    sum = entries.joins(:movement).where("movements.kind = 'opening' OR #{Entry::COUNTS_FROM} <= ?", day).sum(:minor_units)
    Money.new(minor_units: sum, currency:)
  end

  # What was in it at the start of opened_on, as text for a form.
  def starting_balance
    @starting_balance || (opening&.entry_for(self)&.money || Money.new(minor_units: 0, currency:) if persisted?)&.to_plain_s
  end

  def starting_balance=(text)
    @starting_balance = text.to_s
  end

  # Whether anything has happened in it since it was opened.
  def used? = later_movements.exists?

  # The money to and from an account that Tuppence can't see, for each currency. Its own side of the ledger is what went there.
  def flows
    sums = [entries.where(minor_units: ...0), entries.where(minor_units: 1..)].map { |some| some.group(:currency).sum(:minor_units) }
    sums.flat_map(&:keys).uniq.sort_by { |currency| user.currency_order(currency) }.map do |currency|
      came, went = sums.map { |sum| Money.new(minor_units: sum.fetch(currency, 0).abs, currency:) }
      Flow.new(came:, went:)
    end
  end

  # Changes the details of an account or category. Returns false if they aren't valid, or if it's been closed since it
  # was loaded. If it's gone altogether, it's not found.
  def change(details)
    transaction do
      reload(lock: true)
      !closed? && update(details)
    end
  end

  # Puts away an account the owner has stopped using, keeping its history. Returns false, and changes nothing, if there's
  # still money in it. Movement makes sure that its balance stays at zero.
  def close
    transaction do
      reload(lock: true)
      next true if closed?
      next false unless balance.zero?

      update!(closed_on: Date.current)
    end
  end

  def reopen = update!(closed_on: nil)

  # Deletes the account and everything in it. Returns false, and changes nothing, if it's been used and that wasn't
  # expected. The other side of a transfer stays, as money in or out, so other accounts keep their balances.
  def remove(even_if_used: false)
    transaction do
      reload(lock: true)
      next false if used? && !even_if_used

      update!(closed_on: nil) if closed?
      movements.includes(entries: :account).to_a.each { |movement| movement.leave_out(self) }
      destroy!
      # There's nothing left to plan with. What those plans put in buckets in other accounts is still there.
      empty = user.plans.where.missing(:plan_accounts).to_a
      BucketEntry.where(plan: empty).update_all(plan_id: nil, plan_line_id: nil)
      empty.each(&:destroy!)
      true
    end
  end

  # Removes a category. What was in it stays, without one. Only the ledger's side changes, and by the same amounts, so
  # this doesn't need to go through each movement. Its rules go too, so another rule may fit what they'd sorted.
  # They let go of it first, as money in that they'd put here is only a refund while they say so.
  #
  # It does the same for an account that Tuppence can't see, whose payments become spending or income again.
  def remove_category
    transaction do
      reload(lock: true)
      raise ArgumentError, "#{kind} can't be removed" if !sorted_into? || uncategorised?

      own_rules = user.category_rules.where(category: self)
      CategorySorter.new(user, without: own_rules.to_a).call if own_rules.any?
      if unseen?
        CATEGORY_KINDS.each { |way| entries.joins(:movement).where(movements: {kind: way}).update_all(account_id: user.ledger_account(way).id) }
      else
        entries.update_all(account_id: user.ledger_account(kind).id)
      end
      destroy!
      CategorySorter.new(user).call
    end
  end

  private

  def opening = movements.find_by(kind: "opening")

  def later_movements = movements.where.not(kind: "opening")

  def typed_starting_balance = Money.parse(starting_balance.presence || "0", currency)

  def opens_before_its_movements
    first = later_movements.minimum(:date) if persisted? && opened_on
    errors.add(:opened_on, "can't be after its first movement, on #{first.to_fs(:day)}") if first && first < opened_on
  end

  def starting_balance_is_an_amount
    return unless @starting_balance && Money::DECIMAL_PLACES.key?(currency)

    errors.add(:starting_balance, "doesn't look like an amount. Try something like 1234.50") unless typed_starting_balance
  end

  def record_starting_balance
    amount = typed_starting_balance
    opening&.destroy!
    @starting_balance = nil
    return if amount.zero?

    user.movements.new(kind: "opening", date: opened_on, description: "Starting balance")
      .move_money(from: user.ledger_account("opening"), to: self, amount:)
      .save!
  end
end
