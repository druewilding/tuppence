# Fetches what's new in an account at the bank, and adds it to the ledger.
class BankFetch
  class Failed < StandardError; end

  # The owner stopped this fetch or started another, so it mustn't write anything more.
  class Replaced < StandardError; end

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

    write { set_start(payments, balance, balance_on) } if @bank_account.sets_start?
    added = add(new_ones(payments))
    write do
      @bank_account.update!(last_fetched_at: started, last_added: added, last_unreadable: unreadable.size, sets_start: false,
        problem: nil, balance_minor_units: balance&.minor_units, balance_on:)
    end
    # The other end may have arrived in an earlier fetch, from another bank.
    join_transfers
    # After the transfers, as only payments without a category can be joined.
    sort_into_categories
  end

  private

  # The payments are safely here by now, so a problem with this isn't a problem with the fetch.
  def join_transfers
    TransferFinder.new(user).join
  rescue => error
    Rails.logger.error("Joining transfers failed: #{error.class}")
  end

  def sort_into_categories
    CategorySorter.new(user).call
  rescue => error
    Rails.logger.error("Sorting into categories failed: #{error.class}")
  end

  # Everything is written through this, which checks that the account is still this fetch's to write to.
  def write
    BankAccount.transaction do
      mine = BankAccount.lock.exists?(id: @bank_account.id, account_id: @account.id, fetch_token: @bank_account.fetch_token)
      raise Replaced unless mine

      yield
    end
  end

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

    first_day = payments.first.date
    stored = @account.bank_transactions.where(date: (first_day - MOVED)..).order(:id).to_a
    from_here, from_elsewhere = stored.partition { |row| row.source == source_name }
    # The earlier ones aren't in this fetch, unless the bank has moved them into it.
    earlier, from_here = from_here.partition { |row| row.date < first_day }

    left = pair(payments, from_here) { |payment| payment.reference && [payment.reference, payment.date, payment.money] }
    left = pair(left, from_here) { |payment| [payment.text, payment.date, payment.money] }
    left = pair(left, from_here) { |payment| [payment.date, payment.money] }
    left = left.reject do |payment|
      rows = [from_here, earlier].find { |some| some.any? { |row| moved?(row.payment, payment) } }
      rows&.delete_at(rows.index { |row| moved?(row.payment, payment) })
    end
    # The account here may have followed another one at a bank before. That could be the same one with a new identity,
    # such as after two banks merge, or a different one. So it has to say the same thing too.
    pair(left, from_elsewhere) { |payment| payment.text.presence && [payment.text, payment.date, payment.money] }
  end

  # Takes out the payments that are the same as a stored one, and the stored ones they're the same as.
  def pair(payments, rows, &same)
    by_key = rows.group_by { |row| same.call(row.payment) }
    payments.reject do |payment|
      key = same.call(payment)
      match = by_key[key]&.shift if key
      rows.delete(match) if match
    end
  end

  def moved?(before, after)
    after.reference && before.reference == after.reference && before.money == after.money && (before.date - after.date).abs <= MOVED
  end

  # Along with any from before the account started, if the owner has moved its start back since. Gives how many there are
  # to see.
  def add(payments)
    rows = payments.map do |payment|
      @account.bank_transactions.new(source: source_name, date: payment.date, minor_units: payment.money.minor_units, details: payment.details)
    end
    rows = (@account.bank_transactions.where(too_early: true, date: @account.reload.opened_on..).to_a + rows).sort_by.with_index { |row, index| [row.date, index] }
    by_hand = added_by_hand(rows)
    rows.each_slice(AT_ONCE) { |some| write { some.each { |row| add_one(row, by_hand[row]) } } }
    rows.count(&:movement)
  end

  def add_one(row, by_hand)
    row.too_early = row.date < @account.opened_on
    row.movement = (still_by_hand(by_hand, row) || record(row.payment)) unless row.too_early || row.minor_units.zero?
    row.save!
  end

  # Finds what the owner typed in before the bank mentioned it, which keeps what they called it. The closest days go
  # first, across all the payments, so that one can't take another's.
  def added_by_hand(rows)
    return {} if rows.empty?

    days = (rows.first.date - NEARBY)..(rows.last.date + NEARBY)
    waiting = unmatched.where(date: days).order(:id).pluck(:id, :date, "entries.minor_units")
      .map { |id, date, minor_units| {id:, date:, minor_units:} }.group_by { |movement| movement[:minor_units] }
    found = {}.compare_by_identity
    (0..NEARBY).each do |apart|
      rows.each do |row|
        next if found.key?(row) || row.date < @account.opened_on

        some = waiting[row.minor_units].to_a
        index = some.index { |movement| (movement[:date] - row.date).abs == apart }
        found[row] = some.delete_at(index)[:id] if index
      end
    end
    found
  end

  # It may have been changed or deleted since it was found.
  def still_by_hand(id, row) = id && unmatched.find_by(id:, entries: {minor_units: row.minor_units})

  def unmatched
    Movement.by_hand.joins(:entries).where(entries: {account_id: @account.id})
      .where("NOT EXISTS (SELECT 1 FROM bank_transactions WHERE movement_id = movements.id AND bank_transactions.account_id = ?)", @account.id)
  end

  def source_name = @bank_account.identification_hash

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
