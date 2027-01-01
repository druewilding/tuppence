require "application_system_test_case"

class LedgerSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup { sign_in_browser }

  test "deleting an account after seeing what goes" do
    gone = add_account("Test account", starting_balance: "100")
    add_movement("transfer", "40", account: gone, to_account_id: add_account.id, description: "")
    visit account_url(gone)
    click_on "Change this account"
    click_on "Delete this account…"
    assert_text "1 transfer"
    fill_in "To delete it, type its name", with: "Test account"
    click_on "Delete it for good"

    assert_text "Deleted Test account."
    assert_text "40.00kr"
    assert_no_browser_problems
  end

  test "pointing at an account's line says what was there that day" do
    account = add_account(starting_balance: "100")
    add_movement("spending", "130", account:, date: 20.days.ago.to_date)
    visit account_url(account)
    assert_no_selector ".klods-chart__words"
    line = find(".klods-chart__items")
    half = line.native.size.width / 2
    page.driver.browser.action.move_to(line.native, 1 - half, 0).perform
    assert_selector ".klods-chart__words", text: "#{Date.current.months_ago(3).to_fs(:day)}: 100.00kr", count: 1
    page.driver.browser.action.move_to(line.native, half - 1, 0).perform
    assert_selector ".klods-chart__words", text: "#{Date.current.to_fs(:day)}: -30.00kr", count: 1
    find("h1").hover
    assert_no_selector ".klods-chart__words"
    assert_no_browser_problems
  end

  test "account names have room beside their lines on a phone" do
    add_account("Budgetkonto", starting_balance: "12345.67")
    on_a_phone do
      visit accounts_url
      assert_selector ".klods-sparkline"
      lines = page.evaluate_script("[...document.querySelectorAll('.klods-list .money-row__what strong, .klods-list .money-row__what small')].map((words) => words.getClientRects().length)")
      assert_equal [1, 1], lines
      assert_no_sideways_scrolling
    end
  end

  test "signing out stays in sight, however long the menu is" do
    12.times { |number| add_account("Pot #{number}") }
    in_sight = -> { page.evaluate_script("(() => { const box = document.querySelector('.menu__end button').getBoundingClientRect(); return box.height > 0 && box.bottom <= innerHeight })()") }
    visit accounts_url
    assert in_sight.call
    on_a_phone do
      visit accounts_url
      click_on "More pages"
      assert_selector "aside", text: "Pot 9"
      assert in_sight.call
      within("aside") { click_on "Security" }
      assert_selector "h1", text: "Security"
    end
  end

  test "from a first account to moving money abroad" do
    visit root_url
    click_on "Add an account"
    fill_in "Name", with: "Everyday"
    select "DKK", from: "Currency"
    fill_in "How much was in it at the start of that day?", with: "1.000,00"
    click_on "Add account"
    assert_text "Added Everyday."

    click_on "Add an account"
    fill_in "Name", with: "Pounds"
    select "GBP", from: "Currency"
    click_on "Add account"
    assert_text "Added Pounds."

    within("aside") { click_on "Money" }
    click_on "Add money out"
    fill_in "How much?", with: "45"
    fill_in "What was it?", with: "Coffee"
    select "Everyday (DKK)", from: "From which account?"
    click_on "Add"
    assert_text "Added Coffee."
    assert_text "-45.00kr"

    click_on "Move money"
    fill_in "How much?", with: "455"
    select "Everyday (DKK)", from: "From"
    select "Pounds (GBP)", from: "To"
    click_on "Add"
    assert_text "is needed, because Pounds is in GBP"
    # Chrome mentions that the form was refused, and nothing else.
    assert_match(/422/, page.driver.browser.logs.get(:browser).map(&:message).sole)
    fill_in "How much arrived?", with: "52.30"
    click_on "Add"
    assert_text "455.00kr → £52.30"

    find("a", text: "Coffee").click
    accept_confirm { click_on "Delete Coffee" }
    assert_text "Deleted Coffee."

    click_on "Home"
    assert_text "545.00kr"
    assert_text "£52.30"
    assert_no_browser_problems
    assert_ledger_balances
  end
end
