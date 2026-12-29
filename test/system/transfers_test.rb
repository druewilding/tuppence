require "application_system_test_case"

class TransfersSystemTest < ApplicationSystemTestCase
  include LedgerHelpers
  include BankHelpers

  setup do
    sign_in_browser
    pretend = PretendBank.new
    connection = owner.bank_connections.create!(bank_name: PretendBank::NAME, country: "DK", valid_until: 90.days.from_now, state_digest: "x")
    connection.approve("pretend", source: pretend)
    connection.bank_accounts.where(currency: "DKK").each do |bank_account|
      bank_account.open_account(name: bank_account.label, kind: bank_account.kind)
      BankFetch.new(bank_account, source: pretend).call
    end
  end

  test "joining up transfers, separating one, and undoing the rest" do
    visit root_url
    within("aside") { click_on "Transfers" }
    assert_text "“To rainy day savings” arrives as “From everyday account”."
    click_on "Yes, join them up"
    assert_text(/Joined up 5\d transfers/)
    assert_text "Nothing new to ask you about."

    transfer = owner.movements.where(kind: "transfer").newest_first.first
    visit edit_movement_url(transfer)
    click_on "This isn't a transfer"
    assert_text "That's money out and money in again."

    within("aside") { click_on "Transfers" }
    accept_confirm { click_on "Undo" }
    assert_text "Undone."
    assert_text "Are these transfers?"
    click_on "No, leave them"
    assert_text "I'll leave those as money out and money in."
    click_on "Ask me again"
    assert_text "Are these transfers?"
    assert_equal 0, owner.movements.where(kind: "transfer").count
    assert_no_browser_problems
    assert_ledger_balances
  end
end
