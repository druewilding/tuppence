require "test_helper"

class LedgerTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup { @everyday = add_account(starting_balance: "1,000.00") }
  teardown { assert_ledger_balances }

  test "spending leaves an account and income arrives in it" do
    add_movement("spending", "45", account: @everyday)
    add_movement("income", "200.50", account: @everyday)

    assert_equal "1,155.50 DKK", @everyday.balance.to_s
    assert_equal({"DKK" => {in: money(200_50), out: money(45_00)}}, MoneyMonth.new(owner).totals)
  end

  test "a transfer isn't spending or income" do
    savings = add_account("Savings", kind: "savings")
    add_movement("transfer", "300", account: @everyday, to_account_id: savings.id)

    assert_equal ["700.00 DKK", "300.00 DKK"], [@everyday, savings].map { |account| account.balance.to_s }
    assert_equal ["1,000.00 DKK"], owner.balances.map(&:to_s)
    assert_empty MoneyMonth.new(owner).totals
  end

  test "a transfer between currencies cancels out in each of them" do
    pounds = add_account("Pounds", currency: "GBP")
    transfer = add_movement("transfer", "900", account: @everyday, to_account_id: pounds.id, arriving: "103.45")

    assert_equal 4, transfer.entries.count
    assert_equal ["100.00 DKK", "103.45 GBP"], owner.balances.map(&:to_s)
    assert_empty MoneyMonth.new(owner).totals
  end

  test "changing a movement replaces its entries" do
    coffee = add_movement("spending", "45", account: @everyday)
    savings = add_account("Savings")
    form = MovementForm.new(movement: Movement.find(coffee.id), date: Date.current, description: "Tea", account_id: savings.id, amount: "30")

    assert form.save
    assert_equal 2, coffee.reload.entries.size
    assert_equal ["1,000.00 DKK", "-30.00 DKK"], [@everyday, savings].map { |account| account.balance.to_s }
  end

  test "when a movement is changed twice at once, the last change wins and its money counts once" do
    coffee = add_movement("spending", "45", account: @everyday, description: "Coffee")
    forms = [["Tea", "30"], ["Coffee", "20"]].map do |description, amount|
      movement = Movement.find(coffee.id).tap { |stale| stale.entries.load }
      MovementForm.new(movement:, date: Date.current, description:, account_id: @everyday.id, amount:)
    end

    assert forms.all?(&:save)
    assert_equal 2, coffee.entries.reload.size
    assert_equal "Coffee", coffee.reload.description
    assert_equal "980.00 DKK", @everyday.balance.to_s
  end

  test "a movement deleted in the meantime stays deleted" do
    coffee = add_movement("spending", "45", account: @everyday)
    form = MovementForm.new(movement: Movement.find(coffee.id), date: Date.current, description: "Tea", account_id: @everyday.id, amount: "30")
    coffee.destroy!

    assert_raises(ActiveRecord::RecordNotFound) { form.save }
    assert_equal "1,000.00 DKK", @everyday.balance.to_s
  end

  test "a change that's refused leaves everything as it was" do
    coffee = add_movement("spending", "45", account: @everyday)
    form = MovementForm.new(movement: Movement.find(coffee.id), date: 2.years.ago, description: "Tea", account_id: @everyday.id, amount: "30")

    assert_not form.save
    assert_match(/is before Everyday starts/, form.errors[:date].first)
    assert_equal "955.00 DKK", @everyday.balance.to_s
    assert_equal "Something", coffee.reload.description
  end

  test "a movement whose sides don't match is refused" do
    movement = owner.movements.new(kind: "spending", date: Date.current, description: "Magic")
    assert_not movement.valid?

    movement.entries.build(account: @everyday, minor_units: -10, currency: "DKK")
    movement.entries.build(account: owner.ledger_account("spending"), minor_units: 9, currency: "DKK")
    assert_not movement.valid?
    assert_includes movement.errors[:base], "The money leaving and arriving doesn't match"
  end

  test "an entry has to be in its account's currency" do
    movement = owner.movements.new(kind: "spending", date: Date.current, description: "Muddle")
    movement.move_money(from: @everyday, to: owner.ledger_account("spending"), amount: Money.new(minor_units: 5, currency: "GBP"))

    assert_not movement.valid?
  end

  test "entries and an account's currency never change" do
    assert_raises(ActiveRecord::ReadonlyAttributeError) { @everyday.update!(currency: "GBP") }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { @everyday.entries.first.update!(minor_units: 1) }
  end

  test "nobody can use someone else's account" do
    stranger = User.create!(passkey_handle: "stranger")
    theirs = add_account(user: stranger)

    form = MovementForm.new(movement: owner.movements.new(kind: "spending"), date: Date.current, description: "Cheeky", account_id: theirs.id, amount: "1")
    assert_not form.save
    movement = owner.movements.new(kind: "spending", date: Date.current, description: "Cheeky")
      .move_money(from: theirs, to: owner.ledger_account("spending"), amount: money(1))
    assert_not movement.valid?
    assert_equal ["1,000.00 DKK"], owner.balances.map(&:to_s)
  end

  test "starting balances can change, go below zero or be nothing" do
    @everyday.update!(starting_balance: "-1.234,50")
    assert_equal "-1,234.50 DKK", @everyday.balance.to_s
    assert_equal "-1234.50", Account.find(@everyday.id).starting_balance

    @everyday.update!(name: "Daily")
    assert_equal "-1,234.50 DKK", @everyday.balance.to_s

    @everyday.update!(starting_balance: "")
    assert_equal "0.00 DKK", @everyday.balance.to_s
    assert_not @everyday.update(starting_balance: "lots")
  end

  test "the starting balance moves with the day the account starts" do
    earlier = 2.years.ago.to_date
    @everyday.update!(opened_on: earlier)

    assert_equal [earlier], @everyday.movements.pluck(:date)
    assert_equal "1,000.00 DKK", @everyday.balance.to_s
  end

  test "an account can't start after its first movement, or in the future" do
    add_movement("spending", "1", account: @everyday, date: 3.days.ago.to_date)

    assert_not @everyday.update(opened_on: Date.current)
    assert_not Account.new(user: owner, name: "Later", kind: "cash", currency: "DKK", opened_on: Date.tomorrow).valid?
    assert @everyday.update(opened_on: 3.days.ago.to_date)
  end

  test "a closed account is put away at zero, and keeps its history" do
    spare = add_account("Spare", currency: "GBP")
    book = add_movement("spending", "10", account: spare)
    assert_not spare.close

    add_movement("income", "10", account: spare)
    assert spare.close
    assert_equal ["1,000.00 DKK"], owner.balances.map(&:to_s)
    assert_equal 2, MoneyMonth.new(owner, account: spare).movements.size

    assert_raises(RuntimeError) { add_movement("spending", "1", account: spare) }
    assert_not book.reload.destroy
    form = MovementForm.for(Movement.find(book.id))
    form.description = "Birthday book"
    assert form.save, "only its amounts are fixed"
    form = MovementForm.for(Movement.find(book.id))
    form.amount = "11"
    assert_not form.save
    assert_equal "0.00 GBP", spare.balance.to_s

    spare.reopen
    assert form.save
  end

  test "money can't be added to an account that was closed a moment ago" do
    form = late_payment(on: Date.current)
    add_movement("spending", "1000", account: @everyday)
    assert Account.find(@everyday.id).close

    assert_not form.save
    assert_match(/Everyday is closed/, form.errors[:base].first)
  end

  test "an account deleted a moment ago is refused" do
    form = late_payment(on: Date.current)
    Account.find(@everyday.id).remove

    assert_not form.save
    assert_match(/isn't here any more/, form.errors[:base].first)
    assert_empty form.accounts
  end

  test "a payment can't slip in before an account whose start has just moved" do
    form = late_payment(on: 5.days.ago.to_date)
    Account.find(@everyday.id).change(opened_on: 2.days.ago.to_date)

    assert_not form.save
    assert_match(/is before Everyday starts/, form.errors[:date].first)
  end

  test "a transfer that has just become spending isn't saved over" do
    old = add_account("Old")
    transfer = add_movement("transfer", "50", account: @everyday, to_account_id: old.id)
    form = MovementForm.for(Movement.find(transfer.id))
    form.accounts
    old.remove(even_if_used: true)

    assert_not form.save
    assert_equal [Movement::CHANGED], form.errors[:base]
    assert_equal "950.00 DKK", @everyday.balance.to_s
  end

  test "an account closed a moment ago can't be changed" do
    add_movement("spending", "1000", account: @everyday)
    stale = Account.find(@everyday.id)
    assert @everyday.close

    assert_not stale.change(name: "Daily", starting_balance: "5")
    assert stale.closed?
    assert_equal ["Everyday", "0.00 DKK"], [stale.reload.name, stale.balance.to_s]
  end

  test "deleting a used account leaves the other accounts' balances alone" do
    pounds = add_account("Pounds", currency: "GBP", starting_balance: "5")
    gone = add_account("Gone", starting_balance: "2000")
    add_movement("spending", "45", account: gone)
    add_movement("transfer", "300", account: gone, to_account_id: @everyday.id, description: "")
    add_movement("transfer", "100", account: @everyday, to_account_id: gone.id, description: "Payback")
    add_movement("transfer", "900", account: gone, to_account_id: pounds.id, arriving: "103.45", description: "London")
    before = [@everyday, pounds].map { |account| account.balance.to_s }

    assert gone.remove(even_if_used: true)
    assert_equal before, [@everyday, pounds].map { |account| account.balance.to_s }
    assert_equal [["London", "income"], ["Payback", "spending"], ["Transfer from Gone", "income"]],
      owner.movements.by_hand.pluck(:description, :kind).sort
    assert_equal %w[DKK GBP], MoneyMonth.new(owner).totals.keys
    assert_not Account.exists?(gone.id)
  end

  test "closed accounts can be deleted, and stay at zero when the other one is" do
    old = add_account("Old")
    add_movement("transfer", "50", account: @everyday, to_account_id: old.id)
    add_movement("transfer", "50", account: old, to_account_id: @everyday.id)
    assert old.close
    assert @everyday.remove(even_if_used: true)
    assert_equal "0.00 DKK", old.balance.to_s
    assert old.closed?
    assert old.remove(even_if_used: true)
    assert_equal 0, Movement.count
  end

  test "an account that's been used is only deleted on purpose" do
    spare = add_account("Spare", starting_balance: "5")
    add_movement("spending", "1", account: @everyday)

    assert spare.remove
    assert_not @everyday.remove
    assert_equal ["Everyday"], owner.accounts.money.pluck(:name)
  end

  test "two accounts can't share a name, whatever its capitals" do
    assert_not owner.accounts.new(name: "everyday", kind: "cash", currency: "DKK", opened_on: Date.current).valid?
  end

  test "a transfer needs two accounts, and both amounts if their currencies differ" do
    pounds = add_account("Pounds", currency: "GBP")
    savings = add_account("Savings")

    assert_equal [:to_account_id], problems(to_account_id: @everyday.id)
    assert_equal [:to_account_id], problems(to_account_id: nil)
    assert_equal [:arriving], problems(to_account_id: pounds.id)
    assert_equal [:arriving], problems(to_account_id: savings.id, arriving: "9")
    assert_empty problems(to_account_id: savings.id, arriving: "10,00")
  end

  test "amounts have to be more than zero" do
    ["", "0", "-5", "lots"].each { |amount| assert_equal [:amount], problems(kind: "spending", amount:), amount }
  end

  test "months skip to the nearest one with something in it" do
    travel_to Date.new(2026, 12, 15) do
      # Opened by this test's clock, not the real one.
      account = add_account("Then")
      add_movement("spending", "1", account:, date: Date.new(2026, 3, 31))
      month = MoneyMonth.new(owner)

      assert_empty month.movements
      assert_equal Date.new(2026, 3), month.previous
      assert_nil month.following
      march = MoneyMonth.new(owner, start: month.previous)
      assert_equal 1, march.movements.size
      assert_nil march.previous
      assert_equal Date.new(2026, 12), march.following
    end
  end

  test "deleting the owner deletes their ledger" do
    add_movement("spending", "1000", account: @everyday)
    @everyday.close
    owner.reload.destroy!

    assert_equal 0, Account.count + Movement.count + Entry.count
  end

  private

  def money(minor_units) = Money.new(minor_units:, currency: "DKK")

  # A form that has already loaded its accounts, but not saved yet.
  def late_payment(on:)
    MovementForm.new(movement: owner.movements.new(kind: "spending"), date: on, description: "Late", account_id: @everyday.id, amount: "5")
      .tap(&:accounts)
  end

  def problems(kind: "transfer", amount: "10", **)
    form = MovementForm.new(movement: owner.movements.new(kind:), date: Date.current, description: "x", account_id: @everyday.id, amount:, **)
    form.valid?
    form.errors.attribute_names
  end
end
