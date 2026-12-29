# Fetches what's new in an account at the bank, and adds it to the ledger.
class BankFetch
  class Failed < StandardError; end

  # Looks this far back each time, as banks can be late with things.
  OVERLAP = 30.days
  # How many days apart the bank and the owner can be about when something happened.
  NEARBY = 4
  # How many days a payment can move by, if the bank changes its mind.
  MOVED = 5
  # Written a few at a time, so that the rest of Tuppence isn't kept waiting for the database.
  AT_ONCE = 50

  # The bank's balance without payments that are still on their way comes first, then the best of the rest.
  BALANCES = %w[ITBD CLBD XPCD ITAV CLAV].freeze

  def initialize(bank_account, browser: {}, source: BankSource.current)
    @bank_account = bank_account
    @account = bank_account.account
    @browser = browser
    @source = source
  end

  def call
    from = @bank_account.last_fetched_at&.to_date&.-(OVERLAP)
    started = Time.current
    settled = @source.transactions(@bank_account.uid, from:, browser: @browser)
      .map { |details| BankPayment.new(details, @account.currency) }.select(&:settled?)
    payments, unreadable = settled.partition(&:readable?)
    # Banks send the newest first.
    payments = payments.reverse.sort_by.with_index { |payment, index| [payment.date, index] }
    balance, balance_on = read_balance

    set_start(payments, balance, balance_on) if @bank_account.sets_start?
    added = add(new_ones(payments))
    @bank_account.update!(last_fetched_at: started, last_added: added, last_unreadable: unreadable.size, sets_start: false,
      problem: nil, balance_minor_units: balance&.minor_units, balance_on:)
  end

  private

  def read_balance
    balances = @source.balances(@bank_account.uid, browser: @browser)
      .filter_map { |details| [details, BankPayment.money(details["balance_amount"], @account.currency)] if BALANCES.include?(details["balance_type"]) }
    details, money = balances.select(&:last).min_by { |details, _| BALANCES.index(details["balance_type"]) }
    # A closing balance is from the end of a day, which may not be today.
    day = Date.iso8601(details["reference_date"]) if details && details["balance_type"] == "CLBD" && details["reference_date"]
    [money, day]
  end

  # Starts a new account at its first payment, with whatever makes it end up at the bank's balance.
  def set_start(payments, balance, balance_on)
    opened_on = [payments.first&.date, @account.movements.by_hand.minimum(:date), Date.current].compact.min
    counted = balance_on ? payments.select { |payment| payment.date <= balance_on } : payments
    start = balance ? counted.map(&:money).reduce(balance, :-) : Money.new(minor_units: 0, currency: @account.currency)
    return if @account.change(opened_on:, starting_balance: start.to_plain_s)

    raise Failed, "I couldn't work out what was in it to begin with."
  end

  # The payments that weren't in an earlier fetch. Banks' own references can be missing, repeated or changed, so this
  # pairs each payment with one that's stored, the surest ways first. As a fetch has everything from its first day on,
  # anything that's really new is left over: a second coffee on the same day has nothing to pair with.
  def new_ones(payments)
    return [] if payments.empty?

    stored = @account.bank_transactions.where(date: payments.first.date..).order(:id).map(&:payment)
    left = payments
    pair = lambda do |&same|
      by_key = stored.group_by(&same)
      left = left.reject do |payment|
        key = same.call(payment)
        match = by_key[key]&.shift if key
        stored.delete_at(stored.index { |other| other.equal?(match) }) if match
        match
      end
    end
    pair.call { |payment| payment.reference && [payment.reference, payment.date, payment.money] }
    pair.call { |payment| [payment.text, payment.date, payment.money] }
    pair.call { |payment| [payment.date, payment.money] }
    left.reject do |payment|
      index = stored.index { |other| moved?(other, payment) }
      stored.delete_at(index) if index
    end
  end

  def moved?(before, after)
    after.reference && before.reference == after.reference && before.money == after.money && (before.date - after.date).abs <= MOVED
  end

  def add(payments)
    payments.each_slice(AT_ONCE) do |some|
      Movement.transaction { some.each { |payment| add_one(payment) } }
    end
    payments.size
  end

  def add_one(payment)
    movement = added_by_hand(payment) || record(payment) unless payment.money.zero? || payment.date < @account.opened_on
    @account.bank_transactions.create!(movement:, date: payment.date, minor_units: payment.money.minor_units, details: payment.details)
  end

  # Something the owner typed in before the bank mentioned it. It keeps what they called it.
  def added_by_hand(payment)
    Movement.by_hand.joins(:entries)
      .where(entries: {account_id: @account.id, minor_units: payment.money.minor_units})
      .where(date: (payment.date - NEARBY)..(payment.date + NEARBY))
      .where("NOT EXISTS (SELECT 1 FROM bank_transactions WHERE movement_id = movements.id AND bank_transactions.account_id = ?)", @account.id)
      .min_by { |movement| [(movement.date - payment.date).abs, movement.id] }
  end

  def record(payment)
    arriving = payment.money.positive?
    movement = user.movements.new(kind: arriving ? "income" : "spending")
    ledger = ledger_accounts[movement.kind]
    # The bank may be in tomorrow already.
    date = [payment.date, Date.current].min
    saved = movement.record(description: payment.description, date:, from: arriving ? ledger : @account,
      to: arriving ? @account : ledger, amount: payment.money.abs)
    saved ? movement : raise(Failed, movement.errors.full_messages.to_sentence)
  end

  def user = @account.user

  def ledger_accounts = @ledger_accounts ||= Hash.new { |found, kind| found[kind] = user.ledger_account(kind) }
end
