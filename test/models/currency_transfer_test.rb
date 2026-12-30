require "test_helper"

# Money that leaves in kroner and arrives in pounds, by way of someone who changes it.
class CurrencyTransferTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12)
    @here = add_account("Here", opened_on: Date.new(2026, 1, 1))
    @abroad = add_account("Abroad", currency: "GBP", opened_on: Date.new(2026, 1, 1))
  end

  test "it's suggested with its prices, and joined when accepted, though it arrives before it leaves" do
    send_money(1, "-9000.00", "1000.00")
    send_money(2, "-12250.00", "1400.00")
    send_money(3, "-10800.00", "1200.00")
    balances = [@here, @abroad].map(&:balance)
    suggestion = finder.suggestions.sole
    assert_predicate suggestion, :exchange?
    assert_equal [-2, -2, -2], suggestion.pairs.map(&:days)
    assert_equal ["8.75 DKK for each GBP", "9.00 DKK for each GBP"], suggestion.prices.map(&:to_s)

    assert_equal 3, accept(suggestion)
    transfer = owner.movements.by_hand.newest_first.last
    assert_equal ["transfer", Date.new(2026, 1, 12), "-9,000.00 DKK", "1,000.00 GBP"], [transfer.kind, transfer.date, transfer.leaving.money.to_s, transfer.arriving.money.to_s]
    assert_equal balances, [@here, @abroad].map(&:balance)
    assert_ledger_balances
  end

  test "it takes a few to be worth asking about, but then new ones join by themselves" do
    2.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    assert_empty finder.suggestions

    send_money(3, "-9000.00", "1000.00")
    accept(finder.suggestions.sole)
    send_money(4, "-4600.00", "500.00")
    assert_equal 1, finder.join
    assert_equal 4, owner.movements.where(kind: "transfer").count
  end

  test "each goes with the nearest, not with the next one" do
    [[10, 12], [17, 19], [24, 26]].each do |arrives, leaves|
      add(@abroad, "1000.00", "Sam Example", Date.new(2026, 3, arrives))
      add(@here, "-9000.00", "Money Changer", Date.new(2026, 3, leaves))
    end
    assert_equal [-2, -2, -2], finder.suggestions.sole.pairs.map(&:days)
  end

  test "one whose price is nothing like the others is left out, before and after accepting" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    send_money(4, "-7500.00", "1000.00")
    assert_equal 3, accept(finder.suggestions.sole)

    send_money(5, "-11000.00", "1000.00")
    add(@here, "-179.00", "Money Changer", Date.new(2026, 6, 12))
    assert_equal 0, finder.join
    assert_equal [Date.new(2026, 6, 12), Date.new(2026, 5, 12), Date.new(2026, 5, 10), Date.new(2026, 4, 12), Date.new(2026, 4, 10)], finder.one_sided.map(&:date)
  end

  test "pay and a regular bill aren't the same money, however steady they are" do
    4.times do |month|
      add(@here, "30000.00", "Pay", Date.new(2026, month + 1, 28))
      add(@abroad, "-500.00", "Storage", Date.new(2026, month + 1, 28))
    end
    assert_empty finder.suggestions
  end

  test "what a rule has found a category for isn't suggested, but an account that can't be seen is" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    changer = owner.accounts.create!(name: "Changer", kind: "unseen")
    rule = owner.category_rules.create!(words: "money changer", category: changer)
    CategorySorter.new(owner).call
    assert_equal 3, changer.entries.count
    assert_equal 3, finder.suggestions.sole.pairs.size

    rule.update!(category: owner.accounts.categories.find_by!(name: "Travel"))
    CategorySorter.new(owner).call
    assert_empty finder.suggestions
  end

  test "saying no is remembered" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    rule_for(finder.suggestions.sole, accepted: false)
    assert_equal 0, finder.join
    assert_empty finder.suggestions
  end

  test "undoing, or separating one, puts both amounts back" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    before = snapshot
    accept(finder.suggestions.sole)
    assert owner.transfer_rules.sole.undo
    assert_equal before, snapshot

    accept(finder.suggestions.sole)
    assert owner.movements.where(kind: "transfer").first.split(keep_apart: true)
    assert_equal 0, finder.join
    assert_equal({"transfer" => 2, "income" => 1, "spending" => 1}, owner.movements.by_hand.group(:kind).count)
    assert_ledger_balances
  end

  test "an amount the owner has changed since isn't joined" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    rule = rule_for(finder.suggestions.sole)
    sent, arrival = %w[spending income].map { |kind| owner.movements.where(kind:).order(:date).first }
    Movement.find(sent.id).record(description: "x", date: sent.date, from: @here, to: owner.ledger_account("spending"), amount: Money.new(minor_units: 8000_00, currency: "DKK"))

    assert_not sent.join(arrival, rule:)
    assert_equal 6, owner.movements.by_hand.count
  end

  test "one with too few pairs leaves its payments for other kinds" do
    7.times { |month| add(@abroad, "1000.00", "Sam Example", Date.new(2026, month + 1, 10)) }
    {"Money Changer" => 1..4, "Another Changer" => 3..5, "Careful Changer" => 5..7}.each do |name, months|
      months.each { |month| add(@here, "-9000.00", name, Date.new(2026, month, 12)) }
    end

    # The most frequent one leaves Another Changer with only May's, which Careful Changer needs.
    assert_equal({"money changer" => 4, "careful changer" => 3}, finder.suggestions.to_h { |suggestion| [suggestion.key[2], suggestion.pairs.size] })
  end

  test "it shows the ones a rule has sorted too, so that saying yes joins what was shown" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    2.times { |month| send_money(month + 4, "-18000.00", "2000.00") }
    owner.category_rules.create!(words: "money changer", category: owner.accounts.categories.find_by!(name: "Travel"), at_least_minor_units: 10_000_00, currency: "DKK")
    CategorySorter.new(owner).call
    assert_equal 2, owner.movements.where.not(category_rule_id: nil).count

    shown = finder.suggestions.sole
    assert_equal 5, shown.pairs.size
    assert_equal 5, accept(shown)
  end

  test "two close together each keep their own amount" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    add(@abroad, "1000.00", "Sam Example", Date.new(2026, 5, 10))
    add(@abroad, "1050.00", "Sam Example", Date.new(2026, 5, 11))
    add(@here, "-9000.00", "Money Changer", Date.new(2026, 5, 12))
    add(@here, "-9450.00", "Money Changer", Date.new(2026, 5, 13))

    assert_equal ["9.00"], finder.suggestions.sole.pairs.map { |pair| pair.price.amount }.uniq
  end

  test "something that happens to cost the same doesn't take an accepted one's place" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    accept(finder.suggestions.sole)
    savings = add_account("Rainy day", currency: "GBP", opened_on: Date.new(2026, 1, 1))
    add(savings, "-1000.00", "Roof repair", Date.new(2026, 4, 10))
    send_money(4, "-9000.00", "1000.00")

    assert_equal 1, finder.join
    assert_empty finder.suggestions
  end

  test "one that's missing doesn't make the later ones go with the wrong week" do
    start = Date.new(2026, 3, 1)
    arrive = ->(week) { add(@abroad, "1000.00", "Sam Example", start + 7 * week) }
    leave = ->(week) { add(@here, "-9000.00", "Money Changer", start + 7 * week + 2) }
    3.times { |week| [arrive, leave].each { |end_of| end_of.call(week) } }
    accept(finder.suggestions.sole)

    leave.call(3)
    [4, 5, 6].each do |week|
      [arrive, leave].each do |end_of|
        end_of.call(week)
        finder.join
      end
    end
    days = owner.movements.where(kind: "transfer").order(:date).map { |movement| movement.bank_transactions.sort_by(&:minor_units).map(&:date).then { |left, arrived| (arrived - left).to_i } }
    assert_equal [-2] * 6, days
    assert_equal [start + 23], finder.one_sided.map(&:date)
  end

  test "an unusually slow one is joined once nothing better can turn up" do
    3.times { |month| send_money(month + 1, "-9000.00", "1000.00") }
    accept(finder.suggestions.sole)
    add(@here, "-9000.00", "Money Changer", Date.new(2026, 5, 12))
    add(@abroad, "1000.00", "Sam Example", Date.new(2026, 5, 17))
    assert_equal 0, finder.join

    add(@here, "-20.00", "Example Shop", Date.new(2026, 5, 22))
    assert_equal 1, finder.join
  end

  private

  # It arrives on the 10th, and leaves on the 12th.
  def send_money(month, leaving, arriving)
    add(@abroad, arriving, "Sam Example", Date.new(2026, month, 10))
    add(@here, leaving, "Money Changer", Date.new(2026, month, 12))
  end

  def add(account, amount, name, date)
    details = bank_payment(amount, name, on: date)
    details["transaction_amount"]["currency"] = account.currency
    payment = BankPayment.new(details, account.currency)
    ledger = owner.ledger_account(payment.money.positive? ? "income" : "spending")
    from, to = payment.money.positive? ? [ledger, account] : [account, ledger]
    movement = owner.movements.new(kind: ledger.kind)
    assert movement.record(description: name, date:, from:, to:, amount: payment.money.abs)
    account.bank_transactions.create!(source: "example", date:, minor_units: payment.money.minor_units, details:, movement:)
  end

  def finder = TransferFinder.new(User.find(owner.id))

  def rule_for(suggestion, accepted: true)
    owner.transfer_rules.create!(accepted:, **%i[from_account_id to_account_id leaving_words arriving_words].zip(suggestion.key).to_h)
  end

  def accept(suggestion)
    rule_for(suggestion)
    finder.join
  end

  def snapshot
    owner.movements.reload.map { |movement| [movement.kind, movement.date, movement.description, movement.entries.map { |entry| [entry.account_id, entry.minor_units] }.sort, movement.bank_transactions.map(&:id).sort] }.sort
  end
end
