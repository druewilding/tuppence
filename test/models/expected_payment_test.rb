require "test_helper"

class ExpectedPaymentTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include ConnectedAppHelpers
  include BankHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    @account = add_account("Here", starting_balance: "10000")
  end

  test "it's ticked off when its payment arrives, which goes in its category" do
    dinner = expect("Cecilie's", "2500", category: "Eating out")
    from_bank("-2380", "CECILIE BISTRO KBH")
    assert_equal [dinner], find
    movement = dinner.reload.movement
    assert_equal ["Eating out", nil], [movement.category.name, movement.category_rule]
    assert_ledger_balances
  end

  test "it needs to be sure, and otherwise only asks" do
    tickets = expect("Film at Grand Teater", "192")
    dinner = expect("Cecilie's", "2500")
    # Too much, another shop, too early, and another account.
    much = from_bank("-3500", "Cecilie's")
    other = from_bank("-192", "Example Shop")
    from_bank("-192", "Grand Teatret", on: Date.current - 3)
    elsewhere = from_bank("-192", "Grand Teatret", account: add_account("There"))
    assert_empty find
    assert_equal [[other, elsewhere], [much]], [tickets, dinner].map { |expected| maybe(expected) }

    from_bank("-192", "Grand Teatret")
    assert_equal [tickets], find
  end

  test "each payment is only for one of them, and the closest amount wins" do
    small, big = expect("Example Café", "50"), expect("Example Café", "60")
    payment = from_bank("-58", "Example Café")
    assert_equal [big], find
    assert_not small.tick_off(payment)
    assert_empty maybe(small)
    assert_predicate small.reload, :waiting?
  end

  test "a payment that wasn't it goes back to how it was, and isn't tried again" do
    owner.category_rules.new(words: "Cecilie", category: category("Fun")).change({})
    dinner = expect("Cecilie's", "2500", category: "Eating out")
    payment = from_bank("-2500", "Cecilie's")
    CategorySorter.new(owner).call
    find
    assert_equal "Eating out", payment.reload.category.name

    assert dinner.untick
    assert_equal "Fun", payment.reload.category.name
    assert payment.category_rule
    assert_empty find
    assert_predicate dinner.reload, :waiting?
    assert_ledger_balances
  end

  test "its note is added to its payment, and comes off again if that wasn't it" do
    dinner = expect("Cecilie's", "2500")
    dinner.update!(note: "With Sam")
    payment = from_bank("-2500", "Cecilie's")
    payment.update!(note: "By the harbour")
    assert_equal [dinner], find
    assert_equal "By the harbour\nWith Sam", payment.reload.note
    assert dinner.untick(for_good: false)
    assert_equal ["By the harbour", "With Sam"], [payment.reload.note, dinner.reload.note]

    find
    payment.reload.update!(note: "My own words")
    assert dinner.reload.untick
    assert_equal ["My own words", "With Sam", nil], [payment.reload.note, dinner.reload.note, dinner.payment_note_before]
  end

  test "it leaves a payment in the category the owner chose" do
    payment = from_bank("-2500", "Cecilie's")
    payment.record(description: "Cecilie's", date: payment.date, from: @account, to: category("Fun"), amount: Money.new(minor_units: 2500_00, currency: "DKK"))
    dinner = expect("Cecilie's", "2500", category: "Eating out")
    find
    assert_equal "Fun", payment.reload.category.name
    dinner.reload.untick
    assert_equal "Fun", payment.reload.category.name
  end

  test "it waits again if its payment is deleted" do
    dinner = expect("Cecilie's", "2500")
    from_bank("-2500", "Cecilie's").tap { find }.destroy!
    assert_predicate dinner.reload, :waiting?
  end

  test "an app can't use it to find out who the owner paid" do
    app = make_token.connected_app
    guess = expect("Alex Example", "500", connected_app: app)
    payment = from_bank("-450", "Alex Example")
    assert_empty find
    assert_empty ExpectedPaymentFinder.new(owner).maybe(guess, app:)
    assert_equal [payment], maybe(guess)
    # Being connected again doesn't get around it.
    guess.update!(made_by: "Claude")
    app.destroy!
    assert_empty find
    guess.reload.update!(connected_app: make_token.connected_app.tap { |again| again.update!(sees_names: true) })
    assert_equal [guess], find
  end

  test "one that an app added is ticked off by a shop's payment" do
    dinner = expect("Cecilie's", "2500", connected_app: make_token.connected_app)
    from_bank("-2450", "CECILIE BISTRO", merchant_category_code: "5812")
    assert_equal [dinner], find
  end

  test "a fetch from the bank ticks it off" do
    dinner = expect("Cecilie's", "2500")
    with_bank do |bank|
      bank.payments = [bank_payment("-2500", "Cecilie's")]
      bank.balance = "7500"
      bank_account = connect_bank(bank).bank_accounts.first
      bank_account.update!(account: @account)
      BankFetch.new(bank_account).call
    end
    assert dinner.reload.movement
  end

  test "it's in the plan as if it had arrived, so nothing changes when it does" do
    plan = owner.plans.create!(starts_on: PAYDAY, ends_on: Date.new(2027, 1, 29), accounts: [@account])
    eating = plan.lines.create!(kind: "category", name: "Eating out", category: category("Eating out"), account: @account, minor_units: 2000_00)
    unexpected = plan.lines.create!(kind: "unexpected", name: "Unexpected", account: @account, minor_units: 600_00)
    travel_to 1.day.from_now
    sums = -> {
      fresh = Plan.find(plan.id)
      stills = [eating, unexpected].map { |line| fresh.progress.leaving(fresh.lines.find(line.id)).still.minor_units }
      safe = SafeToSpend.new(owner).lines.sole
      [fresh.left(@account), safe.amount, safe.once_arrived].map(&:minor_units) + stills
    }
    assert_equal [7400_00, 7400_00, 7400_00, 2000_00, 600_00], sums.call

    expect("Cecilie's", "2500", category: "Eating out")
    assert_equal [7400_00, 7400_00, 7400_00, 0, 100_00], sums.call
    from_bank("-2500", "Cecilie's")
    find
    assert_equal [7400_00, 7400_00, 7400_00, 0, 100_00], sums.call

    # More than was kept for the unexpected.
    expect("Example Vet", "300")
    assert_equal [7200_00, 7200_00, 7200_00, 0, 0], sums.call
  end

  test "it isn't counted twice if the plan already has it" do
    plan = owner.plans.create!(starts_on: PAYDAY, ends_on: Date.new(2027, 1, 29), accounts: [@account])
    named = plan.lines.create!(kind: "other", name: "Dentist", account: @account, minor_units: 900_00)
    regular = plan.lines.create!(kind: "bill", name: "Example Power", regular_key: "example power", account: @account, minor_units: 400_00)
    left = Plan.find(plan.id).left(@account)
    expect("Dentist", "900")
    expect("Example Power", "400")
    fresh = Plan.find(plan.id)
    assert_equal left, fresh.left(@account)
    assert_equal [true, true], [named, regular].map { |line| fresh.progress.leaving(fresh.lines.find(line.id)).seen? }
    assert_not PlanSummary.all_paid?([PlanSummary.new(fresh, @account)])
  end

  test "an earlier visit to the same shop isn't it" do
    from_bank("-110", "Netto", on: Date.yesterday)
    from_bank("-35", "Example Café", on: Date.yesterday)
    travel 1.minute
    shop, coffee = expect("Netto", "100"), expect("Example Café", "35")
    assert_empty find
    assert_equal [1, 1], [shop, coffee].map { |expected| maybe(expected).size }
    from_bank("-100", "Netto")
    # The right day and amount settles it, even though two would do.
    assert_equal [shop], find
    assert_equal Date.current, shop.reload.movement.date

    # Something for exactly as much today was here already.
    from_bank("-60", "Example Bakery")
    travel 1.minute
    bread = expect("Example Bakery", "60")
    assert_equal [bread], find
  end

  test "it asks if several payments would do, unless there's one waiting for each" do
    first = expect("Example Café", "35", paid_on: Date.current - 3)
    [2, 1].each { |days| from_bank("-35", "Example Café", on: Date.current - days) }
    assert_empty find
    assert_equal 2, maybe(first).size
    expect("Example Café", "35", paid_on: Date.current - 2)
    assert_equal 2, find.size
  end

  test "short names have to be there in full" do
    food, clothes, kiosk = expect("M&S Food", "100"), expect("H&M", "300"), expect("7-Eleven", "50")
    from_bank("-90", "Asian Food Market")
    from_bank("-290", "Hans M Hansen")
    assert_empty find
    from_bank("-340", "H & M 0123 KBH")
    from_bank("-45", "7ELEVEN")
    assert_equal [clothes, kiosk].to_set, find.to_set
    from_bank("-91", "M&S FOOD LONDON")
    assert_equal [food], find
  end

  test "a payment after payday is for the next plan" do
    plan = owner.plans.create!(starts_on: PAYDAY, ends_on: Date.new(2027, 1, 29), accounts: [@account])
    travel_line = plan.lines.create!(kind: "category", name: "Travel", category: category("Travel"), account: @account, minor_units: 1000_00)
    expect("Example Campsite", "3000", category: "Travel", paid_on: Date.new(2027, 3, 15))
    fresh = Plan.find(plan.id)
    assert_equal [9000_00, 0], [fresh.left(@account).minor_units, fresh.progress.leaving(fresh.lines.find(travel_line.id)).used.minor_units]
    assert_equal 9000_00, SafeToSpend.new(owner).lines.sole.amount.minor_units
    expect("Example Train", "200", category: "Travel", paid_on: plan.ends_on)
    assert_equal [200_00, 9000_00], SafeToSpend.new(owner).lines.sole.then { |line| [line.expected.minor_units, line.amount.minor_units] }
  end

  test "one from before its account joined the plan comes off the balance, but not off a line" do
    other = add_account("Other")
    plan = owner.plans.create!(starts_on: PAYDAY, ends_on: Date.new(2027, 1, 29), accounts: [other])
    travel_to 1.day.from_now
    plan.plan_accounts.create!(account: @account, account_opened_on: PAYDAY)
    plan = Plan.find(plan.id)
    plan.lines.create!(kind: "category", name: "Eating out", category: category("Eating out"), account: @account, minor_units: 2000_00)
    expect("Cecilie's", "2500", category: "Eating out", paid_on: PAYDAY - 1)
    left = -> { [Plan.find(plan.id).left(@account), SafeToSpend.new(owner).lines.find { |line| line.account == @account }.once_arrived].map(&:minor_units) }
    assert_equal [5500_00, 5500_00], left.call
    from_bank("-2500", "Cecilie's", on: PAYDAY - 1)
    assert_equal 1, find.size
    assert_equal [5500_00, 5500_00], left.call
  end

  test "a payment that the owner wants without a category stays that way" do
    payment = from_bank("-2500", "Cecilie's")
    payment.update!(kept_from_rules: true)
    dinner = expect("Cecilie's", "2500", category: "Eating out")
    assert_equal [dinner], find
    assert_predicate payment.reload.category, :uncategorised?
    dinner.reload.untick
    assert_predicate payment.reload, :kept_from_rules
  end

  test "it has to make sense" do
    [{amount: "lots"}, {amount: ""}, {amount: "-5"}, {name: " "}, {paid_on: nil}, {paid_on: 2.years.from_now}, {account: nil}, {category_id: 0},
      {category: owner.accounts.categories.find_by!(kind: "income")}].each do |wrong|
      expected = owner.expected_payments.new(name: "Example", amount: "5", account: @account, paid_on: Date.current, **wrong)
      assert_not expected.valid?, wrong.inspect
    end
  end

  private

  def expect(name, amount, category: nil, **) = owner.expected_payments.create!(name:, amount:, account: @account, category: category && category(category), paid_on: Date.current, **)

  def category(name) = owner.accounts.categories.find_by!(kind: "spending", name:)

  def find = ExpectedPaymentFinder.new(owner).call

  def maybe(expected) = ExpectedPaymentFinder.new(owner).maybe(expected).map(&:movement)

  # As if it had been fetched, without looking for what it is.
  def from_bank(amount, name, account: @account, on: Date.current, **)
    movement = owner.movements.new(kind: "spending")
    assert movement.record(description: name, date: on, from: account, to: owner.ledger_account("spending"), amount: Money.parse(amount.delete("-"), account.currency))
    account.bank_transactions.create!(movement:, date: on, minor_units: movement.money_entries.sole.minor_units, details: bank_payment(amount, name, **))
    movement
  end
end
