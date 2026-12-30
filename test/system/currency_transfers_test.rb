require "application_system_test_case"

class CurrencyTransfersSystemTest < ApplicationSystemTestCase
  include LedgerHelpers
  include BankHelpers

  setup do
    sign_in_browser
    here = add_account("Here")
    abroad = add_account("Abroad", currency: "GBP")
    5.times do |month|
      day = Date.current - 30 * (month + 1)
      add(abroad, "1000.00", "Sam Example", day)
      add(here, "-#{8800 + 50 * month}.00", "Money Changer", day + 2)
    end
  end

  test "joining up money that changed currency" do
    visit transfers_url
    assert_text "“Money Changer” arrives as “Sam Example”."
    assert_text "Each one cost 8.80 to 9.00 DKK for each GBP, with any fees."
    assert_text "8,800.00 DKK → 1,000.00 GBP"
    assert_no_text "9,000.00 DKK → 1,000.00 GBP"
    find("summary", text: "Show the other 2").click
    assert_text "9,000.00 DKK → 1,000.00 GBP"

    click_on "Yes, join them up"
    assert_text "Joined up 5 transfers"
    assert_no_browser_problems
    assert_ledger_balances
  end

  private

  def add(account, amount, name, date)
    details = bank_payment(amount, name, on: date).merge("transaction_amount" => {"currency" => account.currency, "amount" => amount.delete("-")})
    payment = BankPayment.new(details, account.currency)
    ledger = owner.ledger_account(payment.money.positive? ? "income" : "spending")
    from, to = payment.money.positive? ? [ledger, account] : [account, ledger]
    movement = owner.movements.new(kind: ledger.kind)
    assert movement.record(description: name, date:, from:, to:, amount: payment.money.abs)
    account.bank_transactions.create!(source: "example", date:, minor_units: payment.money.minor_units, details:, movement:)
  end
end
