require "test_helper"

class PayeeSummaryTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup { @account = add_account }

  test "branches and receipt numbers don't split a shop, but currencies and directions do" do
    add_payment "-10", "Example Shop 1234", merchant_category_code: "5411"
    add_payment "-20", "EXAMPLE SHOP 98765432", merchant_category_code: "5411"
    add_payment "-30", "7-Example", merchant_category_code: "5411"
    add_payment "5", "Example Shop"

    payees = summary.payees
    assert_equal [["out", 2], ["in", 1], ["out", 1]].sort, payees.map { [it.direction, it.count] }.sort
    # The refund is known by the shop it's from, even though the bank doesn't say what kind of payment it was.
    assert_includes payees.find { it.direction == "in" }.name, "Example Shop"
    assert_includes payees.map(&:name), "7-Example"
  end

  test "a refund is known by its shop, even if the owner paid there before these days" do
    add_payment "-10", "Example Shop", merchant_category_code: "5411", on: 40.days.ago.to_date
    add_payment "5", "Example Shop"
    add_payment "5", "Alex Example"

    lately = summary(days: 5.days.ago.to_date..)
    assert_equal [["Example Shop", 1], [nil, 1]], lately.payees.map { [it.name, it.count] }.sort_by { |name, _| name ? 0 : 1 }
    assert_equal ["Example Shop"], lately.names.values
  end

  test "accounts that only have a number stay apart" do
    add_payment "-10", "12340001234567"
    add_payment "-10", "12340007654321"

    assert_equal ["To account ending 4321", "To account ending 4567"], summary.payees.map(&:name).sort
  end

  test "hides names unless it's clearly a business" do
    add_payment "-1", "Alex Example"
    add_payment "-2", "Alex Example", merchant_category_code: "4829"
    add_payment "-3", nil, remittance_information: ["Dinner with Sam"]
    add_movement("spending", "4", account: @account, description: "Lunch with Kim")
    assert_equal [nil], summary.payees.map(&:name).uniq
    assert_equal ["Alex Example", "Dinner with Sam", "Lunch with Kim"], summary(show_names: true).payees.map(&:name).sort

    add_payment "-5", "Example Phones ApS"
    add_payment "-6", nil, bank_transaction_code: {"description" => "Payment app Alex Example"}
    add_payment "-7", nil
    assert_equal ["Example Phones ApS", "Money out"], summary.payees.filter_map(&:name).sort
  end

  test "hides who was paid through a card reader or payment app, unless it's a company" do
    ["ZETTLE *ALEX EXAMPLE", "SumUp *Alex", "MobilePay Alex Example", "SQ *ALEX", "PAYPAL *ALEX"].each do |name|
      add_payment "-1", name, merchant_category_code: "7230"
    end
    assert_equal [nil], summary.payees.map(&:name).uniq

    add_payment "-1", "Zettle *Example Hair ApS", merchant_category_code: "7230"
    assert_equal ["Zettle *Example Hair ApS"], summary.payees.filter_map(&:name)
  end

  test "different accounts and places stay apart, even when their numbers are hidden" do
    ["Konto 1234 0001234567", "Konto 1234 0007654321", "1234567", "7654321", "Restaurant 108", "Restaurant 360"].each do |text|
      2.times { add_payment "-10", nil, remittance_information: [text] }
    end

    payees = summary(show_names: true).payees
    assert_equal [2] * 6, payees.map(&:count)
    assert_no_match(/\d{6}/, payees.map(&:name).join(" "))
  end

  test "uses the bank's words, not what the owner wrote about it" do
    movement = add_payment("-10", "Example Cafe", merchant_category_code: "5812")
    movement.update!(description: "Coffee with Alex")

    assert_equal ["Example Cafe"], summary.payees.map(&:name)
  end

  test "leaves out transfers and starting balances, and can leave out what's sorted" do
    @account.change(starting_balance: "500")
    add_movement("transfer", "50", account: @account, to_account_id: add_account("Savings").id)
    assert_empty summary.payees

    fun = owner.accounts.categories.find_by!(name: "Fun")
    add_movement("spending", "5", account: @account, category_id: fun.id, description: "Sorted")
    add_movement("spending", "6", account: @account, description: "Unsorted")
    assert_equal ["Unsorted"], summary(uncategorised_only: true, show_names: true).payees.map(&:name)
  end

  test "hides anything that could be an account number" do
    ["DK50 0040 0440 1162 43", "DK5000400440116243", "GB29 NWBK 6016 1331 9268 19", "1234-0001234567", "1234 0001234567",
      "12-34-56", "+45 12 34 56 78", "4571 0000 0000 0000", "1234\u00a00001234567", "1234 / 0001234567", "0001234567"].each do |number|
      hidden = HiddenNumbers.hide("Rent #{number}")
      assert_equal "Rent [number hidden]", hidden.sub("+", ""), number
    end
    ["Example Shop 1234", "7-Example", "To account ending 6789", "Studio 54 Copenhagen 2100"].each do |text|
      assert_equal text, HiddenNumbers.hide(text)
    end
  end

  private

  def summary(**) = PayeeSummary.new(owner, **)

  # As if it had been fetched from the bank.
  def add_payment(amount, name, **details)
    payment = BankPayment.new(bank_payment(amount, name, **details), "DKK")
    movement = add_movement(payment.money.positive? ? "income" : "spending", payment.money.abs.to_plain_s, account: @account, description: payment.description, date: payment.date)
    @account.bank_transactions.create!(movement:, date: payment.date, minor_units: payment.money.minor_units, details: payment.details)
    movement
  end
end
