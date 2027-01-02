require "test_helper"

class BankFetchTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers
  include ActiveJob::TestHelper

  setup do
    @bank = ExampleBank.new
    @bank_account = connect_bank(@bank).bank_accounts.sole
  end

  test "a new account starts at its first payment, and ends up with the bank's balance" do
    @bank.payments = [
      bank_payment("1000.00", "Example Company", on: 20.days.ago.to_date),
      bank_payment("-45.5", "Example Café", on: 3.days.ago.to_date)
    ]
    @bank.balance = "1204.50"
    account = bring_in

    assert_equal 20.days.ago.to_date, account.reload.opened_on
    assert_equal "250.00", account.starting_balance
    assert_equal "1,204.50kr", account.balance.to_s
    assert_equal ["Example Café", "Example Company"], owner.movements.by_hand.newest_first.map(&:description)
    assert_equal %w[spending income], owner.movements.by_hand.newest_first.map(&:kind)
    assert_predicate @bank_account.difference, :zero?
    assert_equal 2, @bank_account.last_added
    assert_not @bank_account.sets_start?
    assert_ledger_balances
  end

  test "a closing balance doesn't count what came after it" do
    @bank.payments = [bank_payment("100.00", on: 2.days.ago.to_date), bank_payment("-30.00", on: Date.current)]
    @bank.balance = "500.00"
    @bank.balance_details = {"balance_type" => "CLBD", "reference_date" => 1.day.ago.to_date.iso8601}
    account = bring_in

    assert_equal "400.00", account.reload.starting_balance
    assert_equal "470.00kr", account.balance.to_s
    assert_predicate @bank_account.difference, :zero?
  end

  test "an overdrawn account, and one with no payments" do
    @bank.balance = "-250.75"
    account = bring_in

    assert_equal "-250.75kr", account.balance.to_s
    assert_equal Date.current, account.reload.opened_on
  end

  test "a bank that gives no balance" do
    @bank.balance = nil
    @bank.payments = [bank_payment("-30.00")]
    account = bring_in

    assert_equal "-30.00kr", account.balance.to_s
    assert_nil @bank_account.difference
  end

  test "fetching again adds only what's new, even without references" do
    @bank.payments = [bank_payment("-32.00", "Coffee"), bank_payment("-32.00", "Coffee")]
    bring_in
    assert_equal 2, owner.movements.by_hand.count

    fetch
    assert_equal 2, owner.movements.by_hand.count
    assert_equal 0, @bank_account.last_added

    @bank.payments << bank_payment("-32.00", "Coffee")
    fetch
    assert_equal 3, owner.movements.by_hand.count
    assert_equal 1, @bank_account.last_added
  end

  test "repeated references aren't mistaken for the same payment" do
    @bank.payments = [bank_payment("-99.00", "Gym", on: 20.days.ago.to_date, reference: "same")]
    bring_in
    @bank.payments << bank_payment("-99.00", "Gym", on: Date.current, reference: "same")
    fetch

    assert_equal 2, owner.movements.by_hand.count
  end

  test "changed references, words and days don't make duplicates" do
    @bank.payments = [
      bank_payment("-10.00", "Shop A", on: 6.days.ago.to_date, reference: "1"),
      bank_payment("-20.00", "Shop B", on: 6.days.ago.to_date, reference: "2"),
      bank_payment("-30.00", "Shop C", on: 6.days.ago.to_date, reference: "3")
    ]
    bring_in
    @bank.payments = [
      bank_payment("-10.00", "Shop A", on: 6.days.ago.to_date, reference: "new-1"),
      bank_payment("-20.00", "SHOP B LTD", on: 6.days.ago.to_date, reference: "new-2"),
      bank_payment("-30.00", "Shop C", on: 4.days.ago.to_date, reference: "3")
    ]
    fetch

    assert_equal 3, owner.movements.by_hand.count
  end

  test "later fetches ask for a month's overlap" do
    bring_in
    fetch
    assert_equal [nil, 30.days.ago.to_date], @bank.asked.filter_map { |asked| asked[2] if asked.first == :transactions }.unshift(nil)
  end

  test "a deleted payment stays deleted" do
    @bank.payments = [bank_payment("-32.00", "Coffee")]
    bring_in
    owner.movements.by_hand.sole.destroy!
    fetch

    assert_equal 0, owner.movements.by_hand.count
  end

  test "an account that's already here keeps its start, and payments added by hand are matched" do
    account = add_account(opened_on: 10.days.ago.to_date, starting_balance: "100")
    savings = add_account("Savings")
    coffee = add_movement("spending", "32", account:, description: "Coffee with Sam", date: 2.days.ago.to_date)
    transfer = add_movement("transfer", "50", account:, to_account_id: savings.id, date: 1.day.ago.to_date)
    @bank.payments = [
      bank_payment("-5.00", on: 11.days.ago.to_date),
      bank_payment("-32.00", "CAFE 123", on: Date.current),
      bank_payment("-50.00", "Transfer out", on: Date.current),
      bank_payment("-7.00", "Something new", on: Date.current)
    ]
    assert @bank_account.use_account(account.id)
    fetch

    assert_equal "11.00kr", account.balance.to_s
    assert_equal "Coffee with Sam", coffee.reload.description
    assert_equal "transfer", transfer.reload.kind
    assert_equal 4, account.bank_transactions.count
    assert_equal 10.days.ago.to_date, account.reload.opened_on
    fetch
    assert_equal "11.00kr", account.balance.to_s
    assert_ledger_balances
  end

  test "payments that haven't settled wait, and unreadable ones are counted" do
    @bank.payments = [
      bank_payment("-1.00", status: "PDNG"),
      bank_payment("-2.00").merge("transaction_amount" => {"currency" => "EUR", "amount" => "2.00"}),
      bank_payment("-3.00", booking_date: nil),
      bank_payment("-4.001"),
      bank_payment("0.00"),
      bank_payment("-5.00")
    ]
    bring_in

    assert_equal ["-5.00kr"], owner.movements.by_hand.map { |movement| movement.money_entries.sole.money.to_s }
    assert_equal 3, @bank_account.last_unreadable
  end

  test "what a payment is called when the bank says little" do
    @bank.payments = [
      bank_payment("-1.00", nil, remittance_information: ["Card", " 1234 "]),
      bank_payment("-2.00", " ", bank_transaction_code: {"description" => "Fee"}),
      bank_payment("3.00", nil),
      bank_payment("-4.00", "x" * 300)
    ]
    bring_in

    assert_equal ["Card 1234", "Fee", "Money in", "#{"x" * 197}..."], owner.movements.by_hand.order(:id).map(&:description).sort_by { |text| ["Card 1234", "Fee", "Money in"].index(text) || 9 }
  end

  test "a payment that only has a number" do
    {
      ["500.00", "00001234567"] => "From account ending 4567",
      ["-500.00", "0000 1234567"] => "To account ending 4567",
      ["-500.00", "DK00 0000 0000 0012 34"] => "To account ending 1234",
      ["500.00", "00001234"] => "From number ending 1234",
      ["-500.00", "1234567890123456"] => "To number ending 3456",
      ["-32.00", "7-Eleven 104"] => "7-Eleven 104",
      ["-32.00", "2026"] => "2026",
      ["-32.00", "Invoice 00001234567"] => "Invoice 00001234567"
    }.each do |(amount, text), description|
      assert_equal description, BankPayment.new(bank_payment(amount, nil, remittance_information: [text]), "DKK").description
    end
  end

  test "payments that are already here get the new names, except those the owner has named" do
    @bank.payments = [bank_payment("1.00", nil, remittance_information: ["00001234567"]), bank_payment("2.00", nil, remittance_information: ["00007654321"]), bank_payment("-3.00", "Example Shop")]
    bring_in
    first, second = owner.movements.by_hand.order(:id).to_a
    first.update!(description: "00001234567")
    second.update!(description: "From Sam")
    require Rails.root.join("db/migrate/20261230010000_rename_payments_with_only_a_number").to_s
    ActiveRecord::Migration.suppress_messages { RenamePaymentsWithOnlyANumber.new.up }

    assert_equal ["From account ending 4567", "From Sam", "Example Shop"], owner.movements.by_hand.order(:id).map(&:description)
  end

  test "a fetch that was interrupted can start again" do
    @bank.payments = [bank_payment("-10.00", on: 5.days.ago.to_date), bank_payment("-20.00")]
    @bank.balance = "100.00"
    account = bring_in
    @bank_account.update!(sets_start: true, last_fetched_at: nil)
    account.bank_transactions.order(:id).last.tap { |row| row.movement.destroy! }.destroy!
    fetch

    assert_equal "100.00kr", account.balance.to_s
    assert_equal 2, owner.movements.by_hand.count
  end

  test "stopping and starting again doesn't add anything twice" do
    @bank.payments = [bank_payment("-10.00")]
    account = bring_in
    @bank_account.stop
    assert @bank_account.use_account(account.id)
    fetch

    assert_equal 1, owner.movements.by_hand.count
  end

  test "deleting the account forgets what the bank said, and it can be brought in again" do
    @bank.payments = [bank_payment("-10.00")]
    bring_in.remove(even_if_used: true)
    assert_equal 0, BankTransaction.count

    bring_in
    assert_equal 1, owner.movements.by_hand.count
  end

  test "approving again carries on with the same accounts" do
    account = bring_in
    old = @bank_account.bank_connection
    @bank.accounts = [ExampleBank.account(uid: "uid-2"), ExampleBank.account("another")]
    connection = connect_bank(@bank)

    assert_equal [account, nil], connection.bank_accounts.order(:id).map(&:account)
    assert_equal "uid-2", @bank_account.reload.uid
    assert_not BankConnection.exists?(old.id)
  end

  test "a bank that ends the connection, and one that's busy" do
    bring_in
    @bank.error = "ASPSP_RATE_LIMIT_EXCEEDED"
    run_job
    assert_match(/asked too often/, @bank_account.problem)
    assert_predicate @bank_account, :can_fetch?

    @bank.error = "EXPIRED_SESSION"
    run_job
    assert_not @bank_account.reload.can_fetch?
    assert_nil @bank_account.fetching_since
  end

  test "a surprise is remembered without its details" do
    bring_in
    @bank.define_singleton_method(:transactions) { |*, **| raise "secret shop" }
    run_job

    assert_match(/Something went wrong/, @bank_account.problem)
    assert_nil @bank_account.fetching_since
  end

  test "only one fetch at a time" do
    bring_in
    @bank_account.fetch_later
    assert_no_changes(-> { @bank_account.reload.fetching_since }) { @bank_account.fetch_later }
    travel BankAccount::FETCH_LIMIT + 1.second
    assert_changes(-> { @bank_account.reload.fetching_since }) { @bank_account.fetch_later }
  end

  test "accounts that are waiting for their turn are still being fetched" do
    @bank.accounts = [ExampleBank.account("one", uid: "one"), ExampleBank.account("two", uid: "two"), ExampleBank.account("lost", uid: "lost")]
    first, second, lost = connect_bank(@bank).bank_accounts.order(:id).to_a
    [first, second, lost].each { |bank_account| bank_account.open_account(name: bank_account.uid, kind: "current") }
    with_bank(@bank) do
      lost.update!(fetching_since: 10.minutes.ago, fetch_token: "lost")
      travel 6.minutes
      [first, second].each(&:fetch_later)
      travel 10.minutes
      BankAccount.fetch_started(first.reload.fetch_token)
      travel 10.minutes
      assert_predicate first.reload, :fetching?
      assert_predicate second.reload, :fetching?
      assert_not lost.reload.fetching?

      # Even if nothing could be fetched for a while.
      travel 1.hour
      assert_not second.reload.fetching?
      BankAccount.fetch_started(second.fetch_token)
      assert_predicate second.reload, :fetching?
      assert_not first.reload.fetching?
    end
  end

  test "account numbers aren't kept in names" do
    described = BankAccount.describe(ExampleBank.account(details: "Budget 1234 5678 90"))
    assert_equal ["Budget", "1234"], described.values_at(:label, :number_ending)
  end

  test "the report says which details there are, but not what's in them" do
    @bank.payments = [bank_payment("-10.00", "Secret Shop", reference: "a", remittance_information: ["Private"]), bank_payment("-12.00", nil, reference: "a")]
    bring_in
    report = BankReport.lines.join("\n")

    assert_includes report, "Account 1: 2 payments, 1 repeated references"
    assert_includes report, "  different texts: 2, or 2 without their numbers"
    assert_includes report, "  creditor.name: 1"
    assert_includes report, "  remittance_information[]: 1"
    assert_no_match(/Secret|Private|10\.00/, report)
  end

  test "the pretend bank adds up, today and tomorrow" do
    pretend = PretendBank.new
    connection = owner.bank_connections.create!(bank_name: PretendBank::NAME, country: "DK", valid_until: 90.days.from_now, state_digest: "x")
    connection.approve("pretend", source: pretend)
    connection.bank_accounts.each { |bank_account| bank_account.open_account(name: bank_account.label, kind: bank_account.kind) }

    [0, 1].each do |days|
      travel days.days
      connection.bank_accounts.each do |bank_account|
        BankFetch.new(bank_account, source: pretend).call
        assert_predicate bank_account.difference, :zero?
      end
    end
    assert_ledger_balances
  end

  test "a payment that moves is recognised, even if it's the first in the fetch" do
    @bank.payments = [bank_payment("-30.00", on: 6.days.ago.to_date, reference: "3")]
    bring_in
    @bank.payments = [bank_payment("-30.00", on: 4.days.ago.to_date, reference: "3")]
    fetch

    assert_equal 1, owner.movements.by_hand.count
  end

  test "a fetch that's been replaced writes nothing" do
    @bank.payments = [bank_payment("-10.00", on: 9.days.ago.to_date)]
    @bank.balance = "90.00"
    first = @bank_account.open_account(name: "First", kind: "current")
    second = nil
    with_bank(@bank) do
      @bank_account.reload.fetch_later
      row = @bank_account
      answer = @bank.method(:transactions).unbind
      @bank.define_singleton_method(:transactions) do |*args, **options|
        singleton_class.remove_method(:transactions)
        row.reload.stop
        second = row.open_account(name: "Second", kind: "current")
        row.fetch_later
        answer.bind_call(self, *args, **options)
      end
      perform_enqueued_jobs
      assert_equal 0, first.movements.count
      assert_predicate @bank_account.reload, :sets_start?
      assert_predicate @bank_account, :fetching?
      perform_enqueued_jobs
    end

    assert_equal "100.00", second.reload.starting_balance
    assert_equal "90.00kr", second.balance.to_s
    assert_not @bank_account.reload.fetching?
  end

  test "a closing balance from before the account's first payment" do
    @bank.balance = "500.00"
    @bank.balance_details = {"balance_type" => "CLBD", "reference_date" => 1.day.ago.to_date.iso8601}
    bring_in

    assert_predicate @bank_account.difference, :zero?
  end

  test "accounts in several currencies can share a hash, and a currency never changes" do
    account = bring_in
    @bank.accounts = [ExampleBank.account(uid: "uid-2", currency: "XXX")]
    connect_bank(@bank)
    assert_equal ["DKK", "uid-2", account], @bank_account.reload.then { |row| [row.currency, row.uid, row.account] }

    @bank.accounts = [ExampleBank.account(uid: "uid-3", currency: "EUR"), ExampleBank.account(uid: "uid-4")]
    connection = connect_bank(@bank)
    assert_equal [%w[DKK uid-4], %w[EUR uid-3]], connection.bank_accounts.pluck(:currency, :uid).sort
    assert_equal account, @bank_account.reload.account
  end

  test "payments added by hand go to the closest day first" do
    account = add_account(opened_on: 20.days.ago.to_date)
    coffee = add_movement("spending", "32", account:, date: 5.days.ago.to_date)
    @bank.payments = [bank_payment("-32.00", on: 8.days.ago.to_date), bank_payment("-32.00", on: 5.days.ago.to_date)]
    @bank_account.use_account(account.id)
    fetch

    assert_equal [8, 5].map { |days| days.days.ago.to_date }, owner.movements.by_hand.order(:date).map(&:date)
    assert_equal 5.days.ago.to_date, coffee.reload.date
  end

  test "a different account at the bank has its own payments, but the same one with a new identity doesn't" do
    @bank.payments = [bank_payment("-100.00", "Shop A", on: 3.days.ago.to_date), bank_payment("-20.00", "Shop B", on: 3.days.ago.to_date)]
    account = bring_in
    @bank_account.stop
    @bank.accounts = [ExampleBank.account("replacement", uid: "uid-9")]
    @bank_account = connect_bank(@bank).bank_accounts.find_by!(identification_hash: "replacement")
    @bank_account.use_account(account.id)
    @bank.payments = [bank_payment("-100.00", "Something else", on: 3.days.ago.to_date), bank_payment("-20.00", "Shop B", on: 3.days.ago.to_date)]
    2.times { fetch }

    assert_equal ["Shop A", "Shop B", "Something else"], owner.movements.by_hand.map(&:description).sort
  end

  test "moving the start back brings in what's from then, but not what was deleted" do
    account = add_account(opened_on: 3.days.ago.to_date)
    @bank.payments = [bank_payment("-5.00", "Early", on: 60.days.ago.to_date), bank_payment("-6.00", "Late")]
    @bank_account.use_account(account.id)
    fetch
    assert_equal 1, @bank_account.last_added
    owner.movements.by_hand.sole.destroy!

    account.reload.change(opened_on: 70.days.ago.to_date)
    fetch
    assert_equal ["Early"], owner.movements.by_hand.map(&:description)
    fetch
    assert_equal 1, owner.movements.by_hand.count
    assert_ledger_balances
  end

  test "an approval that's been replaced is closed" do
    bring_in
    old = @bank_account.bank_connection
    with_bank(@bank) { perform_enqueued_jobs { connect_bank(@bank) } }

    assert_includes @bank.asked, [:close, old.session_id]
  end

  test "fetches by itself once a night, from five in the owner's time zone" do
    Time.use_zone("Europe/Copenhagen") do
      travel_to Time.zone.local(2026, 12, 29, 12)
      bring_in
      travel_to Time.zone.local(2026, 12, 30, 4, 59)
      assert_equal 0, fetches_at_night
      travel_to Time.zone.local(2026, 12, 30, 5, 37)
      @bank.payments = [bank_payment("-12.00", "Overnight")]
      assert_equal 1, fetches_at_night
      assert_equal ["Overnight"], owner.movements.by_hand.map(&:description)
      assert_empty @bank.asked.last.last, "the owner isn't there"
      travel 1.hour
      assert_equal 0, fetches_at_night

      # One the owner asks for counts too.
      travel_to Time.zone.local(2026, 12, 31, 5, 10)
      run_job
      travel_to Time.zone.local(2026, 12, 31, 5, 37)
      assert_equal 0, fetches_at_night
    end
  end

  test "a night that goes wrong is tried again, but not so often that the bank minds" do
    travel_to Time.zone.local(2026, 12, 29, 12)
    bring_in
    @bank.error = "ASPSP_ERROR"
    travel_to Time.zone.local(2026, 12, 30, 5, 37)
    tries = 24.times.sum { fetches_at_night.tap { travel 1.hour } }
    assert_equal 4, tries

    @bank.error = nil
    assert_equal 1, fetches_at_night
    assert_nil @bank_account.reload.problem
  end

  test "nights leave out accounts that can't be fetched" do
    account = bring_in
    travel 2.days
    account.close
    assert_equal 0, fetches_at_night
    account.reopen
    @bank_account.bank_connection.update!(ended_at: Time.current)
    assert_equal 0, fetches_at_night
    @bank_account.bank_connection.update!(ended_at: nil)
    @bank_account.reload.stop
    assert_equal 0, fetches_at_night
  end

  test "nothing happens at night until banks are set up" do
    bring_in
    travel 2.days
    with_enable_banking(enable_banking_key: "") { NightlyFetchJob.perform_now }
    assert_no_enqueued_jobs only: BankFetchJob
  end

  test "a try just before five still has to wait" do
    travel_to Time.zone.local(2026, 12, 29, 12)
    bring_in
    @bank.error = "ASPSP_ERROR"
    travel_to Time.zone.local(2026, 12, 30, 22, 20)
    run_job
    travel_to Time.zone.local(2026, 12, 31, 4, 37)
    assert_equal [1, 0, 0, 0, 0, 0, 1], 7.times.map { fetches_at_night.tap { travel 1.hour } }
  end

  test "the first fetch is left to the owner, so that history isn't lost" do
    @bank_account.open_account(name: "Everyday", kind: "current")
    @bank.error = "ASPSP_ERROR"
    run_job
    @bank.error = nil
    travel 1.day
    assert_equal 0, fetches_at_night
    assert_predicate @bank_account.reload, :sets_start?
    assert_predicate @bank_account, :stuck?
  end

  private

  # How many times the bank was asked for payments.
  def fetches_at_night
    asked = -> { @bank.asked.count { |asked| asked.first == :transactions } }
    before = asked.call
    with_bank(@bank) { perform_enqueued_jobs { NightlyFetchJob.perform_now } }
    asked.call - before
  end

  def bring_in
    @bank_account.open_account(name: "Everyday", kind: "current").tap { fetch }
  end

  def fetch
    BankFetch.new(@bank_account.reload, source: @bank).call
    @bank_account.reload
  end

  def run_job
    with_bank(@bank) { perform_enqueued_jobs { @bank_account.reload.fetch_later } }
    @bank_account.reload
  end
end
