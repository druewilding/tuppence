require "application_system_test_case"

class ExpectedPaymentsSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  test "what's been spent comes off what's left, wherever the owner looks" do
    account = add_account(starting_balance: "10000")
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    plan.lines.destroy_all
    category = owner.accounts.categories.find_by!(name: "Eating out")
    plan.lines.create!(kind: "category", name: "Eating out", category:, account:, amount: "2000")
    sign_in_browser
    visit root_url
    click_on "Expect a payment"
    within "dialog" do
      fill_in "About how much?", with: "2500"
      fill_in "Where, or what for?", with: "Cecilie's"
      select "Eating out", from: "Category", match: :first
      fill_in "Note", with: "Birthday dinner"
      click_on "Add"
    end
    assert_text "I'm keeping Cecilie's in mind."
    assert_text "7,500.00kr spare"

    visit plan_url(plan)
    assert_text "Expected, but not here yet"
    assert_text "500.00kr over"
    # The script on this page does its own sums.
    visit edit_plan_url(plan)
    assert_selector ".plan-left__amount", text: "7,500.00kr"
    fill_in "Amount in DKK: Eating out", with: "3000"
    assert_selector ".plan-left__amount", text: "7,000.00kr"
    click_on "Save"

    add_movement("spending", "2480", account:, description: "Cecilie's")
    within("aside") { click_on "Expected" }
    assert_text "2,480.00kr, and you expected 2,500.00kr"
    assert_text "Birthday dinner"
    click_on "That wasn't Cecilie's"
    assert_text "I'm still waiting for Cecilie's."
    assert_no_browser_problems
  end
end
