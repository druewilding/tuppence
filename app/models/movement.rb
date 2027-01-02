# Money going from one place to another: spending, income, a transfer between the owner's accounts, or what was in an
# account to begin with. Its entries cancel out in each currency.
#
# "Transfer" is for two accounts that Tuppence knows. Money to or from one that it can't see keeps the kind it arrived with,
# spending or income, which then only says which way it went.
class Movement < ApplicationRecord
  KINDS = %w[spending income transfer opening].freeze
  DEFAULT_TRANSFER = "Transfer"
  CHANGED = "This has changed since you opened it, so I haven't saved anything. Here's how it is now."

  belongs_to :user
  # What the owner accepted that made this a transfer, if Tuppence joined it up from two payments.
  belongs_to :transfer_rule, optional: true
  # The owner's rule that put it in its category, unless they chose the category themselves.
  belongs_to :category_rule, optional: true
  before_destroy :leaves_closed_accounts_alone, unless: :destroyed_by_association
  has_many :entries, dependent: :destroy, autosave: true
  has_many :bank_transactions

  scope :newest_first, -> { order(date: :desc, id: :desc) }
  scope :by_hand, -> { where.not(kind: "opening") }

  # Money in or out that the owner hasn't given a category. A refund without one has been sorted, as they said it's a refund.
  scope :uncategorised, ->(user) {
    ids = Entry.select(:movement_id)
    where(kind: "spending", id: ids.where(account_id: user.ledger_account("spending").id))
      .or(where(kind: "income", id: ids.where(account_id: user.ledger_account("income").id)))
  }

  # What Tuppence may still sort or join up: everything but what the owner has chosen a category for.
  scope :not_sorted_by_owner, ->(user) { uncategorised(user).or(where.not(category_rule_id: nil)) }

  # The ones without a category that the owner's rules may sort.
  scope :waiting_for_rules, ->(user) { uncategorised(user).where(kept_from_rules: false) }

  normalizes :description, with: ->(description) { description.squish }
  # Browsers send line breaks as two characters.
  normalizes :note, with: ->(note) { note.gsub(/\r\n?/, "\n").strip.presence }

  validates :kind, inclusion: {in: KINDS}
  validates :description, presence: true, length: {maximum: 200}
  validates :date, presence: true
  validates :date, comparison: {less_than_or_equal_to: -> { Date.current }, message: "can't be in the future"}, allow_nil: true
  validate :accounts_are_the_owners, :accounts_are_open
  validate :entries_match_their_accounts, :entries_cancel_out
  validate :closed_accounts_keep_their_balance

  # Saves what happened and where the money went. Returns false, and changes nothing, if it isn't valid.
  #
  # Another tab or app may have changed the movement or its accounts since they were loaded, so they're loaded again
  # first. SQLite lets one transaction write at a time, so nothing can change them in between, and the last one to save
  # wins. With `keep_category`, it stays in the category it has by then, whichever one was given. Without a `note`, it keeps
  # the one it has, and an empty one takes it away.
  def record(description:, date:, from:, to:, note: nil, keep_category: false, **amounts)
    transaction do
      loaded_kind = kind
      reload(lock: true) if persisted?
      # Such as a transfer that became spending because the other account was deleted.
      next refuse(CHANGED) if kind != loaded_kind

      category_before = category
      from, to = [from, to].map { |account| account.sorted_into? ? category_before : account } if keep_category && category_before
      accounts = user.accounts.where(id: [from, to]).lock.index_by(&:id)
      gone = [from, to].find { |account| !accounts.key?(account.id) }
      next refuse("That #{gone.category? ? "category" : "account"} isn't here any more. Choose another one.") if gone

      assign_attributes(description:, date:)
      self.note = note if note
      before = where_money_is
      move_money(from: accounts[from.id], to: accounts[to.id], **amounts)
      # It's no longer the two payments that were joined up, so it can't be split into them.
      self.transfer_rule = nil if where_money_is != before
      # The owner knows better than their rule. If they'd rather it had no category, the rules leave it that way.
      if category_before && category != category_before
        self.category_rule = nil
        self.kept_from_rules = category.uncategorised? && (kept_from_rules || !category_before.uncategorised?)
      end
      save
    end
  end

  # Puts money in or out in this category, and changes nothing else, apart from the amount if there's another. Returns
  # false if it can't.
  def sort_into(category, amount: money_entries.sole.money.abs)
    entry = money_entries.sole
    from, to = entry.money.positive? ? [category, entry.account] : [entry.account, category]
    record(description:, date:, from:, to:, amount:)
  end

  # Sets where the money goes, replacing any entries it had. When the accounts have different currencies, `arriving` is
  # what the other one gets. Nothing is saved until the movement is, so
  # use `record` to change one that's already saved.
  def move_money(from:, to:, amount:, arriving: amount)
    entries.each(&:mark_for_destruction)
    add_entry(from, -amount)
    add_entry(to, arriving)
    if amount.currency != arriving.currency
      exchange = user.ledger_account("exchange")
      add_entry(exchange, amount)
      add_entry(exchange, -arriving)
    end
    self
  end

  # Turns this money out, and the same amount arriving in another account, into one transfer. If it changed currency, it's
  # what the banks said left and arrived. Returns false, and changes nothing, if either has been sorted, changed or deleted since they were found, or the owner has changed their mind. No balance changes.
  def join(arrival, rule:)
    # By itself, as TransferFinder carries on with the others if something goes wrong, even when they're all part of a TransferChange.
    transaction(requires_new: true) do
      both = [self, arrival]
      next false unless user.transfer_rules.accepted.exists?(rule.id)
      next false unless Movement.not_sorted_by_owner(user).where(id: both.map(&:id), user:).count == 2

      both.each(&:reload)
      out, into = both.map { |movement| movement.money_entries.sole }
      next false unless out.money.negative? && into.money.positive? && out.account_id != into.account_id
      next false if out.currency == into.currency && out.money != -into.money
      next false if [out, into].any? { |entry| entry.account.closed? }

      rows = both.map { |movement| movement.bank_transactions.to_a }
      # Nothing else would show that an amount had been changed.
      next false if out.currency != into.currency && [out, into].zip(rows).any? { |entry, its_rows| its_rows.none? { |row| row.minor_units == entry.minor_units } }
      next false if rows.first.any? { |row| row.kept_apart_from.intersect?(rows.last.map(&:id)) }

      own_words = both.find { |movement| movement.named_by_owner? }&.description
      both.zip(rows) do |movement, its_rows|
        its_rows.each { |row| row.update!(movement: self, description_before: movement.description, note_before: movement.note, date_before: movement.date, kept_from_rules_before: movement.kept_from_rules) }
      end
      self.note = Movement.both_notes(note, arrival.note)
      arrival.destroy!
      # When it left, unless the other account hadn't started by then.
      assign_attributes(kind: "transfer", transfer_rule: rule, category_rule: nil, description: own_words || DEFAULT_TRANSFER, date: [date, into.account.opened_on].max)
      move_money(from: out.account, to: into.account, amount: out.money.abs, arriving: into.money)
      save!
      true
    end
  end

  # Turns a transfer that was joined up back into the money out and money in that it was. With `keep_apart`, those two
  # won't be joined again, but either can still be joined to another.
  # Returns false, and changes nothing, if it can't. Whoever splits several can leave out `sort`, and sort them all at the end.
  def split(keep_apart: false, sort: true)
    transaction do
      reload(lock: true)
      next refuse(CHANGED) unless joined?
      next false if refuse_closed(money_entries.map(&:account_id))

      out, into = leaving, arriving
      into_rows, out_rows = bank_transactions.partition { |row| row.account_id == into.account_id }
      out_note, into_note = [out_rows, into_rows].map { |rows| rows.first.note_before }
      # If the owner has changed it since, it stays as it is now, with the money that left.
      out_note, into_note = note, nil if note != Movement.both_notes(out_note, into_note)
      arrival = user.movements.new(kind: "income", note: into_note, **as_it_was(into_rows, into))
      arrival.move_money(from: user.ledger_account("income"), to: into.account, amount: into.money).save!
      assign_attributes(kind: "spending", transfer_rule: nil, note: out_note, **as_it_was(out_rows, out))
      move_money(from: out.account, to: user.ledger_account("spending"), amount: out.money.abs)
      save!
      [[into_rows, arrival, out_rows], [out_rows, self, into_rows]].each do |rows, movement, others|
        rows.each do |row|
          row.kept_apart_from |= others.map(&:id) if keep_apart
          row.update!(movement:, description_before: nil, note_before: nil, date_before: nil, kept_from_rules_before: false)
        end
      end
      CategorySorter.new(user, only: [self, arrival]).call if sort
      true
    end
  end

  # The note for a transfer that was two payments.
  def self.both_notes(*notes) = normalize_value_for(:note, notes.compact.uniq.join("\n"))

  # Whether Tuppence made this transfer from two payments.
  def joined? = kind == "transfer" && transfer_rule_id.present?

  # What to call it: the bank's words, with the owner's own name for it in brackets. A transfer only has the one. Load its bank_transactions,
  # with their accounts, before asking many of them.
  def name(description = self.description) = name_of(description).to_s

  # The same while a form has something else in it that couldn't be saved.
  def saved_name = name(description_in_database)

  # The owner's own name for it, or nil if it only has the bank's. Something they added themselves has nothing else, so this is nil too.
  def own_name = name_of(description).own

  # Gives it one, or takes it away with nil. Only for what a bank has named. Nothing about its money changes.
  def give_own_name(name) = update!(description: name_of(name.presence || bank_name).own || bank_name)

  # What the bank called it, or nil if no bank did.
  def bank_name = bank_payment&.description&.squish

  # Whether it's called something else than the bank called it, even if only its capitals are different.
  def named_by_owner? = bank_transactions.none? { |row| row.payment.description.squish == description }

  # Takes an account that's being deleted out of the movement. A transfer becomes money in or out of the other account,
  # and anything else goes altogether.
  def leave_out(account)
    other = money_entries.find { |entry| entry.account_id != account.id }
    return destroy! unless other

    arriving = other.money.positive?
    # It has nothing else to say where the money came from or went.
    self.description = "Transfer #{arriving ? "from" : "to"} #{account.name}" if description == DEFAULT_TRANSFER
    self.kind = arriving ? "income" : "spending"
    self.transfer_rule = nil
    ledger = user.ledger_account(kind)
    move_money(from: arriving ? ledger : other.account, to: arriving ? other.account : ledger, amount: other.money.abs)
    save!
  end

  # The entries in the owner's own accounts. Spending and income have one, and transfers have two.
  def money_entries = kept_entries.select { |entry| entry.account.money? }

  def leaving = money_entries.find { |entry| entry.money.negative? }

  def arriving = money_entries.find { |entry| entry.money.positive? }

  # Where spending went or income came from, or what a refund was for. For money to or from an account that Tuppence can't
  # see, it's that account. Nothing else has one.
  def category = kept_entries.map(&:account).find(&:sorted_into?)

  # Money back from something that was bought. It's income to the account, but it comes off what was spent.
  def refund? = kind == "income" && category&.kind == "spending"

  def entry_for(account) = kept_entries.find { |entry| entry.account_id == account.id }

  private

  def name_of(description) = PaymentName.of(description, bank_payment)

  def bank_payment = (bank_transactions.min_by(&:id)&.payment unless kind == "transfer")

  def refuse(message)
    errors.add(:base, message)
    false
  end

  # What one end of a joined transfer was called, whether rules could sort it, and its day, unless its account starts later
  # than that now.
  def as_it_was(rows, entry)
    row = rows.first
    {description: row.description_before, date: [row.date_before, entry.account.opened_on].max, kept_from_rules: row.kept_from_rules_before}
  end

  def where_money_is = money_entries.map { |entry| [entry.account_id, entry.money] }.to_set

  def kept_entries = entries.reject(&:marked_for_destruction?)

  def add_entry(account, money)
    entries.build(account:, minor_units: money.minor_units, currency: money.currency)
  end

  def accounts_are_the_owners
    errors.add(:base, "Those accounts belong to someone else") if kept_entries.any? { |entry| entry.account.user_id != user_id }
  end

  def accounts_are_open
    return unless date

    account = money_entries.map(&:account).find { |account| account.opened_on > date }
    errors.add(:date, "is before #{account.name} starts, on #{account.opened_on.to_fs(:day)}") if account
  end

  # Looks in the database, since an account may have been closed since this was loaded.
  def closed_accounts_keep_their_balance
    before = persisted? ? Entry.where(movement_id: id).group(:account_id).sum(:minor_units) : {}
    after = kept_entries.group_by(&:account_id).transform_values { |entries| entries.sum(&:minor_units) }
    changed = (before.keys | after.keys).reject { |id| before.fetch(id, 0) == after.fetch(id, 0) }
    refuse_closed(changed)
  end

  def leaves_closed_accounts_alone
    refuse_closed(entries.map(&:account_id))
    throw :abort if errors.any?
  end

  def refuse_closed(account_ids)
    account = Account.closed.lock.find_by(id: account_ids)
    errors.add(:base, "#{account.name} is closed, so its amounts can't change. Reopen it first.") if account
  end

  def entries_match_their_accounts
    wrong = kept_entries.any? { |entry| entry.account.currency && entry.account.currency != entry.currency }
    errors.add(:base, "An amount is in a different currency from its account") if wrong
  end

  def entries_cancel_out
    sums = kept_entries.group_by(&:currency).transform_values { |entries| entries.sum(&:minor_units) }
    errors.add(:base, "The money leaving and arriving doesn't match") unless sums.any? && sums.values.all?(&:zero?)
  end
end
