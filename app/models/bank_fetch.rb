# Fetches what's new in an account at the bank, and adds it to the ledger.
class BankFetch
  include AddsPayments

  # The owner stopped this fetch or started another, so it mustn't write anything more.
  class Replaced < StandardError; end

  # Looks this far back each time, as banks can be late with things.
  OVERLAP = 30.days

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

  def source_name = @bank_account.identification_hash
end
