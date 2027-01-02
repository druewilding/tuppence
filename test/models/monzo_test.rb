require "test_helper"

class MonzoTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers
  include MonzoHelpers
  include ActiveJob::TestHelper

  POT = {id: "pot_1", name: "Rainy day", balance: 50, currency: "GBP", deleted: false}.freeze

  test "nothing is visible until the owner approves it in the app" do
    with_monzo do |monzo|
      connection = BankConnection.start(user: owner, bank_name: "Monzo", country: "GB")
      address = URI(connection.approval_address)
      assert_equal "auth.monzo.com", address.host
      assert_equal "http://localhost:3000/monzo/approved", Rack::Utils.parse_query(address.query)["redirect_uri"]

      connection.sign_in("code")
      assert_equal "MONZO_NOT_APPROVED", assert_raises(BankSource::Error) { connection.finish }.code
      assert_predicate connection.reload, :signed_in?
      monzo.approved_at = Time.current
      connection.finish
      assert_predicate connection, :works?
      assert_equal ["Monzo, ending 1234"], connection.bank_accounts.map(&:full_label)
    end
  end

  test "tokens are encrypted, and no use without the key" do
    with_monzo do |monzo|
      connection = connect_monzo(monzo)
      assert_equal({"access" => "access-1", "refresh" => "refresh-1"}, connection.read_tokens)
      assert_no_match(/access|refresh/, connection.tokens)
      connection.update!(tokens: "nonsense")
      assert_nil connection.read_tokens
      assert_predicate assert_raises(BankSource::Error) { BankSource.for(connection).balances("acc_1") }, :ended?
    end
  end

  test "older payments are kept for when the owner has chosen where they go" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(200_00, "Example Company", at: 400.days.ago), monzo_payment(-5_00, "Example Café", at: 200.days.ago), monzo_payment(-1_00, at: 2.days.ago, settled: false)]
      monzo.balance = 250_00
      connection = perform_enqueued_jobs { connect_monzo(monzo) }
      bank_account = connection.bank_accounts.reload.sole
      assert_equal 3, bank_account.history.size

      travel 1.day
      monzo.payments.last[:settled] = Time.current.iso8601
      monzo.payments << monzo_payment(-2_00, at: 1.hour.ago)
      monzo.balance = 248_00
      account = bring_in(bank_account)
      assert_equal 4, account.movements.by_hand.count
      assert_equal "£248.00", account.balance.to_s
      assert_equal "56.00", account.starting_balance
      assert_predicate bank_account.reload.difference, :zero?
      assert_nil bank_account.history
      assert_ledger_balances
    end
  end

  test "without them, there's what Monzo still gives" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(200_00, at: 400.days.ago), monzo_payment(-5_00, at: 20.days.ago)]
      bank_account = connect_monzo(monzo).bank_accounts.sole
      assert_not bank_account.history_at_risk?
      travel 10.minutes
      assert_predicate bank_account.reload, :history_at_risk?
      assert_equal 1, bring_in(bank_account).movements.by_hand.count
    end
  end

  test "older payments that nobody wanted are forgotten" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-5_00)]
      bank_account = perform_enqueued_jobs { connect_monzo(monzo) }.bank_accounts.sole
      NightlyFetchJob.perform_now
      assert bank_account.reload.history
      travel 8.days
      NightlyFetchJob.perform_now
      assert_nil bank_account.reload.history
    end
  end

  test "declined payments and card checks never arrive, and the rest wait until they've settled" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-9_00, decline_reason: "INSUFFICIENT_FUNDS"), monzo_payment(0), monzo_payment(-3_00, settled: false), monzo_payment(-4_00)]
      monzo.balance = 93_00
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      assert_equal [-4_00], account.bank_transactions.pluck(:minor_units)
      # Monzo has already taken off the one that's waiting.
      assert_equal "£96.00", account.balance.to_s
      assert_predicate bank_account.reload.difference, :zero?

      monzo.payments[2][:settled] = Time.current.iso8601
      2.times { fetch(bank_account) }
      assert_equal "£93.00", account.balance.to_s
      assert_equal 2, account.movements.by_hand.count
    end
  end

  test "more payments than fit on a page, each of them once" do
    with_monzo do |monzo|
      monzo.payments = Array.new(250) { |index| monzo_payment(-1_00, at: 3.days.ago + index.minutes) }
      account = bring_in(connect_monzo(monzo).bank_accounts.sole)
      assert_equal 250, account.movements.by_hand.count
    end
  end

  test "years of payments, even at the very start of a day" do
    with_monzo do |monzo|
      monzo.payments = (0..1400).step(7).map { |days| monzo_payment(-1_00, at: Monzo::ZONE.local(2027, 1, 1) - days.days) }.reverse
      monzo.payments += Array.new(150) { monzo_payment(-1_00, at: 300.days.ago) }
      monzo.payments.sort_by! { |payment| payment[:created] }
      travel_to Time.utc(2027, 1, 1, 12)
      # Some are right where one piece ends and another starts.
      monzo.payments.unshift(monzo_payment(-1_00, at: Monzo::ZONE.local(2027, 1, 1) - (88 + 180).days)).sort_by! { |payment| payment[:created] }
      connection = connect_monzo(monzo)
      assert_equal monzo.payments.size, BankSource.for(connection).transactions("acc_1").size
    end
  end

  test "if the full history ends halfway, it keeps what it has" do
    with_monzo do |monzo|
      monzo.payments = [400, 200, 20].map { |days| monzo_payment(-1_00, at: days.days.ago) }
      source = BankSource.for(connect_monzo(monzo))
      source.define_singleton_method(:pages) do |account, from, before, give_up_at|
        super(account, from, before, give_up_at).tap { monzo.approved_at = 1.hour.ago if from < 100.days.ago }
      end
      assert_equal 2, source.transactions("acc_1").size
    end
  end

  test "a problem that Tuppence doesn't know says what Monzo calls it" do
    with_monzo do |monzo|
      bank_account = connect_monzo(monzo).bank_accounts.sole
      bank_account.open_account(name: "Mine", kind: "current")
      monzo.problem = [400, {code: "bad_request.something_odd", message: "secret"}]
      assert_equal "That didn't work (BAD_REQUEST_SOMETHING_ODD).", fetch(bank_account).problem
    end
  end

  test "a pot has the other side of what the account says" do
    with_monzo do |monzo|
      monzo.pots = [POT, POT.merge(id: "pot_2", name: "Gone", deleted: true)]
      monzo.payments = [monzo_payment(-3_63), pot_payment(-37), pot_payment(-20), pot_payment(7), pot_payment(-10_00, pot: "pot_2")]
      current, pot = connect_monzo(monzo).bank_accounts.order(:id).to_a
      assert_equal ["Rainy day", "savings"], [pot.label, pot.kind]
      bring_in(current)
      savings = bring_in(pot)
      assert_equal "£0.50", savings.balance.to_s
      assert_equal ["From Monzo", "From Monzo", "To Monzo"], savings.movements.by_hand.map(&:description).sort

      suggestions = TransferFinder.new(owner).suggestions
      assert_equal [2, 1], suggestions.map { |suggestion| suggestion.pairs.size }
      assert_equal ["to rainy day", "from monzo"], suggestions.first.key.last(2)
      assert_ledger_balances
    end
  end

  test "a payment has the day it happened in the UK, and says what it was" do
    travel_to Time.utc(2026, 7, 2, 12)
    with_monzo do |monzo|
      monzo.payments = [
        monzo_payment(-4_00, "Example Café", at: Time.utc(2026, 7, 1, 23, 30), notes: "lunch"),
        monzo_payment(-20_00, "Example Bank", merchant: {name: "Example Bank", atm: true}, metadata: {}),
        monzo_payment(-5_00, merchant: nil, counterparty: {name: "Alex Example", account_number: "12345678"}, description: "pizza", scheme: "payport_faster_payments", metadata: {}),
        monzo_payment(-6_00, metadata: {}),
        monzo_payment(-7_00, merchant: nil, counterparty: {name: "Example Gym"}, scheme: "bacs", metadata: {})
      ]
      connection = connect_monzo(monzo)
      described = BankSource.for(connection).transactions("acc_1").reverse
      cafe, cash, person, shop, gym = described.map { |details| BankPayment.new(details, "GBP") }
      assert_equal [Date.new(2026, 7, 2), "Example Café", "5411"], [cafe.date, cafe.description, cafe.shop_kind]
      assert_equal ["lunch", "EXAMPLE SHOP LEEDS GBR"], cafe.details["remittance_information"]
      assert_equal "6011", cash.shop_kind
      assert_equal ["Alex Example", false, false], [person.description, person.shop?, person.business?]
      assert_no_match(/12345678/, described.to_json)
      assert_equal [true, true], [shop.shop?, gym.business?]
    end
  end

  test "access is renewed when it has run out, and only once" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-5_00)]
      connection = connect_monzo(monzo)
      bank_account = connection.bank_accounts.sole
      bring_in(bank_account)
      monzo.expire
      one, another = Array.new(2) { BankSource.for(BankConnection.find(connection.id)) }
      one.balances("acc_1")
      another.balances("acc_1")
      assert_equal "refresh-2", connection.reload.read_tokens["refresh"]
      assert_equal 2, monzo.asked.count { |_, path, _| path == "/oauth2/token" }
    end
  end

  test "an approval that has run out at Monzo needs another, but a problem there doesn't" do
    with_monzo do |monzo|
      connection = connect_monzo(monzo)
      bank_account = connection.bank_accounts.sole
      bring_in(bank_account)
      [[403, "<html>"], [500, {}], [429, {}]].each do |problem|
        monzo.problem = problem
        fetch(bank_account)
        assert_predicate connection.reload, :works?
        assert bank_account.reload.problem
      end
      monzo.problem = nil
      monzo.approved_at = nil
      fetch(bank_account)
      assert_not connection.reload.works?
    end
  end

  test "approving again carries on with the same accounts, and lets go of pots that are gone" do
    with_monzo do |monzo|
      monzo.pots = [POT]
      monzo.payments = [monzo_payment(-5_00), pot_payment(-50)]
      current, pot = connect_monzo(monzo).bank_accounts.order(:id).to_a
      account, savings = bring_in(current), bring_in(pot)
      monzo.pots = []
      travel 80.days
      monzo.payments << monzo_payment(-6_00)
      again = perform_enqueued_jobs { connect_monzo(monzo) }

      assert_equal [again], owner.bank_connections.to_a
      assert_equal [current.id], again.bank_accounts.ids
      assert_equal 3, account.movements.by_hand.count
      assert_equal 1, savings.movements.by_hand.count
      assert_operator again.valid_until, :>, 89.days.from_now
    end
  end

  test "disconnecting ends Tuppence's access" do
    with_monzo do |monzo|
      connect_monzo(monzo).disconnect
      assert_equal ["POST", "/oauth2/logout", {}], monzo.asked.last
      assert_equal 0, BankConnection.count
    end
  end

  test "disconnecting works when the token has run out" do
    with_monzo do |monzo|
      connection = connect_monzo(monzo)
      monzo.expire
      connection.disconnect
      assert_equal %w[/oauth2/logout /oauth2/token /oauth2/logout], monzo.asked.last(3).map(&:second)
      assert_equal 0, BankConnection.count
    end
  end

  test "older payments still count if the owner chooses while they're arriving" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-1_00, at: 400.days.ago), monzo_payment(-2_00)]
      connection = connect_monzo(monzo)
      bank_account = connection.bank_accounts.sole
      account = nil
      during(:pages) { account ||= bank_account.open_account(name: "Mine", kind: "current") }
      BankHistoryJob.perform_now(connection.id)
      assert_equal 2, bank_account.reload.history.size
      travel 10.minutes
      fetch(bank_account)
      assert_equal 2, account.movements.by_hand.count
    end
  end

  test "approving again doesn't shorten the history that's waiting" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-1_00, at: 400.days.ago), monzo_payment(-2_00, at: 2.days.ago)]
      perform_enqueued_jobs { connect_monzo(monzo) }
      travel 1.day
      monzo.payments << monzo_payment(-3_00, at: 1.hour.ago)
      again = connect_monzo(monzo)
      monzo.approved_at = 10.minutes.ago
      BankHistoryJob.perform_now(again.id)
      bank_account = again.bank_accounts.reload.sole
      assert_equal 3, bank_account.history.size
      assert_predicate bank_account, :whole_history?
    end
  end

  test "a history that's cut short is kept, but the owner still hears about it" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-1_00, at: 400.days.ago), monzo_payment(-2_00)]
      connection = connect_monzo(monzo)
      travel 10.minutes
      BankHistoryJob.perform_now(connection.id)
      bank_account = connection.bank_accounts.reload.sole
      assert_equal 1, bank_account.history.size
      assert_predicate bank_account, :history_at_risk?
    end
  end

  test "a brief problem doesn't lose older payments" do
    with_monzo do |monzo|
      monzo.payments = [400, 200, 20].map { |days| monzo_payment(-1_00, at: days.days.ago) }
      connection = connect_monzo(monzo)
      bank_account = connection.bank_accounts.sole
      asked = 0
      during(:pages) { monzo.problem = [500, {}] if (asked += 1) == 3 }
      clear_enqueued_jobs
      BankHistoryJob.perform_now(connection.id)
      assert_equal 2, bank_account.reload.history.size
      assert_not bank_account.whole_history?

      monzo.problem = nil
      assert_enqueued_jobs 1, only: BankHistoryJob
      perform_enqueued_jobs(only: BankHistoryJob)
      assert_equal 3, bank_account.reload.history.size
      assert_predicate bank_account, :whole_history?
    end
  end

  test "days that Monzo wouldn't go back to are remembered, and filled in after approving again" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-1_00)]
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      last_fetched = Date.current
      travel 150.days
      monzo.payments += [monzo_payment(-2_00, at: 120.days.ago), monzo_payment(-3_00, at: 20.days.ago)]
      connect_monzo(monzo)
      monzo.approved_at = 10.minutes.ago
      # Approving has already asked for a fetch.
      perform_enqueued_jobs(only: BankFetchJob)
      bank_account.reload
      assert_equal 2, account.movements.by_hand.count
      assert_equal [last_fetched, 88.days.ago.to_date], [bank_account.missing_from, bank_account.missing_until]

      # Nights after that don't change it.
      travel 2.days
      fetch(bank_account)
      assert_equal [last_fetched, 90.days.ago.to_date], [bank_account.missing_from, bank_account.missing_until]
      perform_enqueued_jobs(only: BankFetchJob) { connect_monzo(monzo) }
      assert_equal 3, account.movements.by_hand.count
      assert_not bank_account.reload.missing_payments?
    end
  end

  test "a payment that takes weeks to settle arrives on the day it was made" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-1_00, at: 1.day.ago), monzo_payment(-90_00, "Example Hotel", settled: false)]
      monzo.balance = -91_00
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      made_on = Date.current
      travel 34.days
      fetch(bank_account)
      assert_predicate bank_account.difference, :zero?
      travel 1.day
      monzo.payments.last[:settled] = Time.current.iso8601
      fetch(bank_account)
      assert_equal made_on, account.movements.by_hand.find_by!(description: "Example Hotel").date
      assert_predicate bank_account.difference, :zero?
    end
  end

  test "old payments that never settled come with the full history" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(50_00, at: 300.days.ago), monzo_payment(-7_00, "Example Ferry", at: 200.days.ago, settled: false),
        monzo_payment(-3_00, "Example Bar", at: 190.days.ago, settled: false), monzo_payment(3_00, "Example Bar", at: 190.days.ago, settled: false)]
      monzo.balance = 43_00
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      assert_equal 4, account.movements.by_hand.count
      assert_equal "0.00", account.starting_balance
      travel 3.days
      fetch(bank_account)
      assert_equal "£43.00", account.balance.to_s
      assert_predicate bank_account.difference, :zero?
    end
  end

  test "a payment that never settles arrives in the end, and only once" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(50_00, at: 1.day.ago), monzo_payment(-7_00, "Example Ferry", settled: false)]
      monzo.balance = 43_00
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      [[59, 1], [2, 2], [20, 2], [30, 2]].each do |days, payments|
        travel days.days
        # It may say so after all.
        monzo.payments.last[:settled] = Time.current.iso8601 if days == 20
        fetch(bank_account)
        assert_equal payments, account.movements.by_hand.count
        assert_predicate bank_account.difference, :zero?
      end
    end
  end

  test "a payment the owner added while Monzo was waiting isn't added again" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(50_00, at: 1.day.ago), monzo_payment(-7_00, "Example Ferry", settled: false)]
      monzo.balance = 43_00
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      add_movement("spending", "7.00", account:)
      travel 61.days
      fetch(bank_account)
      assert_equal 2, account.movements.by_hand.count
      assert_predicate bank_account.difference, :zero?
    end
  end

  test "one that settles late for another amount changes, and keeps its category" do
    with_old_payment do |monzo, bank_account, account, movement|
      movement.sort_into(groceries = owner.accounts.categories.find_by!(name: "Groceries"))
      monzo.payments.last.merge!(amount: -5_00, settled: Time.current.iso8601)
      monzo.balance = 45_00
      2.times { fetch(bank_account) }
      assert_equal [-5_00], account.bank_transactions.where.not(minor_units: 50_00).pluck(:minor_units)
      assert_equal ["£5.00", groceries], [movement.reload.leaving.money.abs.to_s, movement.category]
      assert_not account.bank_transactions.find_by!(minor_units: -5_00).payment.only_old?
      assert_predicate bank_account.difference, :zero?
      assert_ledger_balances
    end
  end

  test "one that settles under another name while it's in a transfer has that name once it's split" do
    with_old_payment do |monzo, bank_account, account, movement|
      savings = add_account("Rainy day", kind: "savings", currency: account.currency, opened_on: account.opened_on)
      into = add_movement("income", "7", account: savings, description: "From Monzo", date: movement.date)
      savings.bank_transactions.create!(source: "example", date: movement.date, minor_units: 7_00, movement: into,
        details: {status: "BOOK", credit_debit_indicator: "CRDT", transaction_amount: {amount: "7", currency: "GBP"}, debtor: {name: "From Monzo"}})
      rule = owner.transfer_rules.create!(from_account: account, to_account: savings, leaving_words: "example ferry", arriving_words: "from monzo", accepted: true)
      assert movement.join(into, rule:)
      old = monzo.payments.last
      name = old[:merchant] ? old[:merchant][:name] : old[:description]
      assert_equal "Example Ferry", name
      old[:merchant] ? old[:merchant][:name] = "Example Ferries" : old[:description] = "Example Ferries"
      old[:settled] = Time.current.iso8601
      fetch(bank_account)
      assert movement.reload.split
      assert_equal ["Example Ferries", nil], [movement.reload.name, movement.own_name]
      assert_ledger_balances
    end
  end

  {"is nothing now" => {amount: 0}, "was declined after all" => {decline_reason: "OTHER"}, "isn't listed any more" => nil}.each do |what, change|
    test "one that #{what} is taken out again" do
      with_old_payment do |monzo, bank_account, account, movement|
        change ? monzo.payments.last.merge!(change) : monzo.payments.pop
        monzo.balance = 50_00
        2.times { fetch(bank_account) }
        assert_not Movement.exists?(movement.id)
        assert_equal 1, account.bank_transactions.count
        assert_predicate bank_account.difference, :zero?
        assert_ledger_balances
      end
    end
  end

  test "one that turns into money in is another payment" do
    with_old_payment do |monzo, bank_account, account, _|
      monzo.payments.last.merge!(amount: 2_00, settled: Time.current.iso8601)
      monzo.balance = 52_00
      fetch(bank_account)
      assert_equal 2, account.movements.by_hand.count
      assert_predicate bank_account.difference, :zero?
    end
  end

  test "one that's too old for Monzo to list stays" do
    with_old_payment do |_, bank_account, account, movement|
      travel 40.days
      fetch(bank_account)
      assert Movement.exists?(movement.id)
      assert_predicate bank_account.difference, :zero?
    end
  end

  test "one that has settled stays, whatever Monzo lists" do
    with_old_payment do |monzo, bank_account, account, movement|
      monzo.payments.last[:settled] = Time.current.iso8601
      fetch(bank_account)
      monzo.payments.pop
      fetch(bank_account)
      assert Movement.exists?(movement.id)
    end
  end

  test "an amount that the owner changed stays" do
    with_old_payment do |monzo, bank_account, account, movement|
      movement.sort_into(movement.category, amount: Money.new(minor_units: 6_00, currency: "GBP"))
      monzo.payments.last.merge!(amount: -5_00, settled: Time.current.iso8601)
      fetch(bank_account)
      assert_equal "£6.00", movement.reload.leaving.money.abs.to_s
    end
  end

  test "one that the owner deleted doesn't come back when it changes" do
    with_old_payment do |monzo, bank_account, account, movement|
      movement.destroy!
      monzo.payments.last.merge!(amount: -5_00, settled: Time.current.iso8601)
      2.times { fetch(bank_account) }
      assert_equal 1, account.movements.by_hand.count
    end
  end

  test "one that was joined up as a transfer leaves the other side as it was" do
    with_old_payment do |monzo, bank_account, account, movement|
      other = add_account("Savings", currency: "GBP")
      arrival = add_movement("income", "7.00", account: other)
      other.bank_transactions.create!(movement: arrival, date: arrival.date, minor_units: 7_00, source: "other", details: bank_payment("7.00"))
      rule = owner.transfer_rules.create!(from_account: account, to_account: other, leaving_words: "example ferry", arriving_words: "example", accepted: true)
      assert movement.join(arrival, rule:)
      monzo.payments.pop
      monzo.balance = 50_00
      fetch(bank_account)
      assert_equal "£7.00", other.balance.to_s
      assert_predicate bank_account.difference, :zero?
      assert_ledger_balances
    end
  end

  test "a payment can't be waiting in the list and settled in the balance" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-7_00, at: 60.days.ago + 1.minute, settled: false)]
      monzo.balance = -7_00
      source = BankSource.for(connect_monzo(monzo))
      assert_equal ["PDNG"], source.transactions("acc_1").pluck("status")
      travel 2.minutes
      assert_equal "0.00", source.balances("acc_1").sole.dig("balance_amount", "amount")
    end
  end

  test "someone else's Monzo doesn't replace the first" do
    first = with_monzo { |monzo| connect_monzo(monzo) }
    second = with_monzo(MonzoHelpers::ExampleMonzo.new(account: "acc_2")) { |monzo| connect_monzo(monzo) }
    assert_equal [first, second], owner.bank_connections.order(:id).to_a
    assert_equal [1, 1], [first, second].map { |connection| connection.bank_accounts.count }
  end

  test "finishing twice at once doesn't list anything twice" do
    with_monzo do |monzo|
      monzo.pots = [POT]
      connection = BankConnection.start(user: owner, bank_name: "Monzo", country: "GB")
      connection.sign_in("code")
      monzo.approved_at = Time.current
      # Both found it before either had finished.
      one, another = Array.new(2) { BankConnection.find(connection.id) }
      [one, another].each(&:finish)
      assert_equal 2, BankAccount.count
    end
  end

  test "an account that was stopped needs its history again" do
    with_monzo do |monzo|
      bank_account = connect_monzo(monzo).bank_accounts.sole
      bring_in(bank_account)
      travel 20.days
      assert_not bank_account.reload.history_at_risk?
      bank_account.stop
      assert_predicate bank_account, :history_at_risk?
    end
  end

  test "it only ever reads" do
    with_monzo do |monzo|
      monzo.pots = [POT]
      connection = connect_monzo(monzo)
      connection.bank_accounts.each { |bank_account| bring_in(bank_account) }
      assert_equal ["/oauth2/token"], monzo.asked.reject { |method, _, _| method == "GET" }.map(&:second).uniq
    end
  end

  test "a client that isn't confidential" do
    with_monzo do |monzo|
      connection = BankConnection.start(user: owner, bank_name: "Monzo", country: "GB")
      monzo.problem = [200, {access_token: "access"}]
      assert_match(/Confidential/, assert_raises(BankSource::Error) { connection.sign_in("code") }.message)
      monzo.problem = [401, {code: "unauthorized.bad_client"}]
      assert_match(/client ID and secret/, assert_raises(BankSource::Error) { connection.sign_in("code") }.message)
      monzo.problem = [400, {code: "bad_request.bad_authorization_code"}]
      assert_equal "EXPIRED_AUTHORIZATION_CODE", assert_raises(BankSource::Error) { connection.sign_in("code") }.code
    end
  end

  test "each country has its own source" do
    assert_kind_of PretendBank, BankSource.in("GB")
    with_enable_banking { assert_nil BankSource.in("GB") }
    with_monzo do
      assert_kind_of Monzo, BankSource.in("GB")
      assert_kind_of PretendBank, BankSource.in("DK")
    end
    with_monzo(monzo_client_secret: "") do
      assert_nil BankSource.in("GB")
      assert_match(/TUPPENCE_MONZO_CLIENT_SECRET/, Monzo.problem)
    end
  end

  private

  # Gives an account with £50.00 in, and £7.00 out that only counts as settled because it's so old.
  def with_old_payment
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(50_00, at: 1.day.ago), monzo_payment(-7_00, "Example Ferry", settled: false)]
      monzo.balance = 43_00
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bring_in(bank_account)
      travel 61.days
      fetch(bank_account)
      assert_predicate bank_account.difference, :zero?
      yield monzo, bank_account, account, account.movements.find_by!(kind: "spending")
    end
  end

  # Runs the block each time Monzo is about to be asked for this.
  def during(name, &block)
    BankSource.instance_variable_get(:@monzo).define_method(name) do |*args|
      block.call
      super(*args)
    end
  end

  def bring_in(bank_account)
    account = bank_account.open_account(name: bank_account.label, kind: bank_account.kind)
    fetch(bank_account)
    account.reload
  end

  def fetch(bank_account)
    perform_enqueued_jobs(only: BankFetchJob) { bank_account.reload.fetch_later }
    bank_account.reload
  end
end
