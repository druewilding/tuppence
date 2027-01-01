require "application_system_test_case"

class BucketsSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  test "making a bucket, putting more in it, and changing what the plan puts in" do
    account = add_account(starting_balance: "1000")
    sign_in_browser
    visit buckets_path
    click_on "A holiday"
    assert_field "What is it for?", with: "Holiday"
    fill_in "Goal", with: "400"
    fill_in "To start with in Everyday", with: "100"
    fill_in "Each month in Everyday", with: "40"
    click_on "Add bucket"
    assert_selector ".bucket-panel", text: "25% full, with 300.00kr to go"

    click_on "Put money in"
    within("dialog") do
      fill_in "How much?", with: "50"
      click_on "Save"
    end
    assert_selector ".bucket-panel", text: "150.00kr"
    click_on "Take money out"
    within("dialog") do
      fill_in "How much?", with: "20"
      click_on "Save"
    end
    assert_selector ".bucket-panel", text: "130.00kr"

    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    visit edit_plan_path(plan)
    assert_selector ".plan-left__amount", text: "830.00kr"
    fill_in "Amount in DKK: Holiday", with: "60"
    assert_selector ".plan-left__amount", text: "810.00kr"
    first(:button, "Save").click
    assert_selector ".plan-tile", text: "60.00kr"
    visit buckets_path
    assert_selector ".bucket-card", text: "190.00kr"
  end
end
