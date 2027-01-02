# Fetches what's new in an account at the bank, and adds it to the ledger.
class BankFetch
  include AddsPayments

  # The owner stopped this fetch or started another, so it mustn't write anything more.
  class Replaced < StandardError; end

  # Looks this far back each time, as banks can be late with things.
  OVERLAP = 30.days

  # How many days a payment can move by, if the bank changes its mind.
  MOVED = 5

  # The bank's balance without payments that are still on their way comes first, then the best of the rest.
  BALANCES = %w[ITBD CLBD XPCD ITAV CLAV].freeze

  def initialize(bank_account, browser: {}, source: BankSource.for(bank_account.bank_connection))
    @bank_account = bank_account
    @account = bank_account.account
    @browser = browser
    @source = source
  end

  def call
    from = first_day
    started = Time.current
    everything = @bank_account.with_history(@source.transactions(@bank_account.uid, from:, browser: @browser))
      .map { |details| BankPayment.new(details, @account.currency) }
    settled = everything.select(&:settled?)
    payments, unreadable = settled.partition(&:readable?)
    # Banks send the newest first.
    payments = payments.reverse.sort_by.with_index { |payment, index| [payment.date, index] }
    balance, balance_on = read_balance

    write { set_start(payments, balance, balance_on) } if @bank_account.sets_start?
    write { update_old_ones(everything) }
    added = add(new_ones(payments))
    write do
      @bank_account.update!(last_fetched_at: started, last_added: added, last_unreadable: unreadable.size, sets_start: false,
        problem: nil, balance_minor_units: balance&.minor_units, balance_on:, history: nil, history_fetched_at: nil, **missing(from))
    end
    # The other end may have arrived in an earlier fetch, from another bank.
    join_transfers
    # After the transfers, as only payments without a category can be joined.
    sort_into_categories
    tick_off_expected_payments
  end

  private

  # Where to start, or nil for as far back as the bank goes. Any days that are missing are worth another try while an
  # approval is new.
  def first_day
    from = (@bank_account.last_fetched_at || @bank_account.history_fetched_at)&.to_date&.-(OVERLAP)
    from = [from, @bank_account.missing_from].min if from && @bank_account.missing_from && @bank_account.bank_connection.just_approved?
    from
  end

  # The days that the bank wouldn't go back to, if there were payments before them. Otherwise the account starts after them.
  def missing(from)
    known_until = @bank_account.last_fetched_at&.to_date
    return {missing_from: nil, missing_until: nil} unless known_until

    @bank_account.still_missing(known_until:, reached: @source.try(:reached, @bank_account.uid) || from)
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

  # Payments that only counted as settled because they were so old may have settled since, for another amount, or been let
  # go. `everything` is what the bank has now, including what's still waiting.
  def update_old_ones(everything)
    complete_from = @source.try(:complete_from, @bank_account.uid)
    return unless complete_from

    now = everything.index_by(&:reference)
    @account.bank_transactions.where(source: source_name, date: complete_from..).select { |row| row.payment.only_old? }.each do |row|
      payment = now[row.payment.reference]
      # Going the other way, it's as good as another payment.
      if payment.nil? || (payment.readable? && payment.money.positive? != row.payment.money.positive?)
        row.destroy! if change_amount(row, nil)
      elsif payment.settled? && payment.readable? && (payment.money == row.payment.money || change_amount(row, payment.money))
        # Or the bank's own earlier words would look like a name from the owner.
        before, movement = row.payment.description.squish, row.movement
        # While it's half of a transfer, its name is kept here for when that's split.
        row.description_before = payment.description.squish if row.description_before == before
        row.update!(minor_units: payment.money.minor_units, details: payment.details)
        movement.update!(description: payment.description) if movement && movement.description == before
      end
    end
  end

  # Gives a stored payment's movement another amount, or deletes it if there's none. If the owner has changed the amount
  # or deleted it, that stays as it is. Returns false if it can't, and then the next fetch tries again.
  def change_amount(row, money)
    movement = row.movement
    return true if movement.nil? || movement.entry_for(@account)&.minor_units != row.minor_units

    if movement.joined?
      return false unless movement.split(sort: false)

      movement = row.reload.movement
    end
    # One that the owner made themselves, so the other account has its money too.
    return true if movement.kind == "transfer"
    return !!movement.destroy unless money

    movement.sort_into(movement.category, amount: money.abs)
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

  def moved?(before, after)
    after.reference && before.reference == after.reference && before.money == after.money && (before.date - after.date).abs <= MOVED
  end

  def source_name = @bank_account.identification_hash
end
