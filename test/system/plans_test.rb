require "application_system_test_case"

class PlansSystemTest < ApplicationSystemTestCase
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
    @here.change(starting_balance: "360000")
    @abroad.change(starting_balance: "900")
    pay(@here, "900", "Example Union", days { |date| date.day == 1 })
    move(@here, @pocket, "1500", days(&:friday?))
    pay(@here, "210", "Example Café", days { |date| date.day % 10 == 0 }, category: "Eating out")
    pay(@abroad, "480", "Example Storage", days { |date| date.day == 2 })
    move(@here, @abroad, "12000", days { |date| date.day == 3 && date.month.odd? }, arriving: "1370")
    [2025, 2026].each { |year| pay(@abroad, "250", "Example Car Tax", Date.new(year, 2, 9), category: "Transport") }
    pay(@abroad, "200", "Example Campsite", [Date.new(2026, 1, 9), Date.new(2026, 2, 6)], category: "Travel")
    sign_in_browser
  end

  test "making a plan and juggling it until it fits" do
    visit root_url
    within("aside") { click_on "Plan" }
    check "Here"
    check "Abroad"
    assert_field "When's your next payday?", with: "2027-01-29"
    click_on "Make a plan"
    assert_text "Here's what I expect."
    plan = owner.plans.sole

    # What's left changes as soon as something's typed, in both accounts, but isn't saved.
    assert_left plan.left(@here), plan.left(@abroad)
    fill_in "Amount in DKK: Send to Abroad", with: "9.000,50"
    fill_in "Arriving in GBP: Send to Abroad", with: "1,000"
    fill_in "How many times: To Pocket", with: "4"
    fill_in "Amount in GBP: Savings", with: "-260"
    here, abroad = plan.left(@here) + dkk(2999_50) + dkk(1500_00), plan.left(@abroad) - gbp(370_00) + gbp(260_00)
    assert_left here, abroad
    assert_text "Not saved yet"
    check "Done: Example Union"
    assert_left here + dkk(900_00), abroad
    fill_in "Amount in DKK: Buffer", with: "lots"
    assert_css ".plan-left__amount", text: "?"
    fill_in "Amount in DKK: Buffer", with: "100"

    # Every button saves everything, and what the page says then is what the server worked out.
    click_on "Add Example Campsite"
    assert_text "Added Example Campsite."
    assert_no_text "Not saved yet"
    assert_no_button "Add Example Campsite"
    assert_left here + dkk(900_00) - dkk(100_00), abroad - gbp(400_00)
    plan.reload
    assert_left plan.left(@here), plan.left(@abroad)

    click_on "Take out Example Campsite"
    assert_text "Took out Example Campsite."
    fill_in "What is it?", with: "New shoes"
    fill_in "How much?", with: "600"
    click_on "Add to the plan"
    assert_field "Amount in DKK: New shoes", with: "600.00"
    on_a_phone { assert_no_sideways_scrolling }

    fill_in "Amount in DKK: New shoes", with: "lots"
    click_on "Save"
    assert_text "I haven't saved anything yet"
    assert_field "Amount in DKK: New shoes", with: "lots"
    assert_text "Not saved yet"
    dismiss_confirm { within("aside") { click_on "Rules" } }
    fill_in "Amount in DKK: New shoes", with: "550"
    click_on "Save"
    assert_text "Saved."
    assert_css ".klods-donut", count: 2
    within("aside") { click_on "Rules" }
    within("aside") { click_on "Plan" }
    click_on "Change the plan"
    assert_field "Amount in DKK: New shoes", with: "550.00"

    accept_confirm { click_on "Delete this plan" }
    assert_text "Deleted that plan."
    assert_ledger_balances
    assert_empty page.driver.browser.logs.get(:browser).map(&:message).reject { |message| message.include?("422") }
  end

  test "a row in the plan leads to its category, and its payments still unfold" do
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    travel_to Date.new(2027, 1, 5).noon
    pay(@here, "700", "Example Café", Date.new(2027, 1, 4), category: "Eating out")
    sign_in_browser
    visit plan_url(plan)

    row = find(".plan-pot", text: "Eating out")
    within(row) do
      assert_no_link "Example Café"
      find("summary").click
      assert_link "Example Café"
    end
    # A little off the middle of the picture, as asking for the middle fails when a link is on top.
    row.find(".klods-avatar").click(x: 1, y: 1)
    assert_selector "h1", text: "Eating out"
  end

  test "a plan keeps up with payments, and what's left keeps up with typing" do
    plan = Plan.start(owner, account_ids: [@here.id, @abroad.id], ends_on: Date.new(2027, 1, 29))
    plan.lines.find_by!(account: @here, kind: "unexpected").update!(minor_units: 500_00)
    plan.lines.find_by!(account: @here, kind: "savings").update!(minor_units: 600_00)
    travel_to Date.new(2027, 1, 5).noon
    move(@here, add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1)), "600", Date.new(2027, 1, 4))
    pay(@here, "910", "Example Union", Date.new(2027, 1, 1))
    move(@here, @pocket, "1500", Date.new(2027, 1, 1))
    pay(@here, "700", "Example Café", Date.new(2027, 1, 4), category: "Eating out")
    move(@here, @abroad, "12000", Date.new(2027, 1, 4), arriving: "1360")
    sign_in_browser
    visit edit_plan_url(plan)
    plan.reload
    assert_left plan.left(@here), plan.left(@abroad)
    assert_field "Done: Example Union", checked: true, disabled: true
    assert_field "Arrived: Send to Abroad", checked: true, disabled: true
    assert_text "1 of 5 done, the last on Fri 1 Jan 2027"

    find("summary", text: "Done on Fri 1 Jan 2027, 910.00kr").click
    assert_link "Example Union"
    assert_text "700.00kr so far, 70.00kr over"
    assert_field "Done: Savings", checked: true, disabled: true
    # Planning to save more means it isn't done yet.
    before = plan.left(@here)
    fill_in "Amount in DKK: Savings", with: "1000"
    assert_left before - dkk(400_00), plan.left(@abroad)
    assert_no_css ".plan-line--paid", text: "Savings"
    fill_in "Amount in DKK: Savings", with: "600"
    assert_left before, plan.left(@abroad)
    # The 70 that went over for eating out came off the unexpected. Planning for it gives that back.
    left = plan.left(@here)
    fill_in "Amount in DKK: Eating out", with: "700"
    assert_left left - dkk(70_00), plan.left(@abroad)
    fill_in "Amount in DKK: Eating out", with: "800"
    assert_left left - dkk(170_00), plan.left(@abroad)
    assert_text "700.00kr so far, 100.00kr left"
    fill_in "How many times: To Pocket", with: "3"
    assert_left left - dkk(170_00) + dkk(3000_00), plan.left(@abroad)
    click_on "Save"
    assert_text "Saved."
    plan.reload
    assert_equal left - dkk(170_00) + dkk(3000_00), plan.left(@here)
    assert_css "[data-summary='#{@here.id}'] .klods-donut .klods-stat__value", text: plan.left(@here).to_s
    click_on "Change the plan"
    assert_left plan.left(@here), plan.left(@abroad)
  end

  test "undoing what an app did to the plan" do
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    before = plan.reload.left(@here)
    PlanChange.make(plan, app: make_token.connected_app, added: [PlanLine.new(plan:, account: @here, kind: "other", name: "Dentist", minor_units: 800_00)])
    visit plan_url(plan)
    assert_text "Added Dentist in Here: 800.00kr"
    assert_text "Spare\n#{before - dkk(800_00)}"
    accept_confirm { click_on "Undo: Added Dentist" }
    assert_text "Undone."
    assert_text "Spare\n#{before}"
    assert_no_button "Undo: Added Dentist"
  end

  test "a payment changed from the plan leaves the plan ready to use" do
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    travel_to Date.new(2027, 1, 5).noon
    pay(@here, "700", "Example Café", Date.new(2027, 1, 4), category: "Eating out")
    sign_in_browser
    visit edit_plan_url(plan)
    find("summary", text: "700.00kr so far").click
    click_on "Example Café"
    within("dialog") do
      fill_in "How much?", with: "650"
      click_on "Save"
    end
    assert_text "Saved Example Café."
    assert_text "650.00kr so far"
    assert_no_selector "dialog"
    # A dialog can be out of sight and still keep the rest of the page from being used.
    assert_not page.evaluate_script("document.querySelector('dialog').matches(':modal')")
    fill_in "Amount in DKK: Buffer", with: "100"
    assert_text "Not saved yet"
    click_on "Save"
    assert_text "Saved."
    assert_no_browser_problems
  end

  test "adding an account keeps what was typed" do
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    visit edit_plan_url(plan)
    fill_in "Amount in DKK: Buffer", with: "100"
    fill_in "How many times: To Pocket", with: "4"
    click_on "Add Pocket…"
    within("dialog") do
      assert_text "Spare in Pocket"
      assert_text "4 × 1,500.00kr"
      click_on "Not now"
    end
    assert_no_selector "dialog"
    assert_equal 1, plan.reload.accounts.size
    assert_text "Not saved yet"

    click_on "Add Pocket…"
    on_a_phone { assert_no_sideways_scrolling }
    within("dialog") { click_on "Add to the plan" }
    assert_text "Added Pocket, with what I expect there."
    assert_no_selector "dialog"
    assert_not page.evaluate_script("document.querySelector('dialog').matches(':modal')")
    assert_field "Amount in DKK: Buffer", with: "100.00", count: 1
    assert_field "Arrived: To Pocket", checked: false
    assert_css ".plan-left__account", text: "Spare in Pocket"
    assert_equal plan.reload.left(@pocket).to_s, find(".plan-left__account", text: "Pocket").find(".plan-left__amount").text
    on_a_phone { assert_no_sideways_scrolling }

    fill_in "Amount in DKK: Unexpected", with: "lots", match: :first
    click_on "Add Abroad…"
    within("dialog") do
      assert_text "needs another look first"
      find("button[aria-label='Close']").click
    end
    assert_no_selector "dialog"
    assert_text "Not saved yet"
    assert_equal 2, plan.reload.accounts.size
    fill_in "Amount in DKK: Unexpected", with: "0", match: :first

    dismiss_confirm { click_on "Remove Pocket from this plan…" }
    assert_equal 2, plan.reload.accounts.size
    accept_confirm { click_on "Remove Pocket from this plan…" }
    assert_text "Removed Pocket from this plan."
    assert_no_css ".plan-left__account", text: "Spare in Pocket"
    assert_equal plan.reload.left(@here).to_s, find(".plan-left__amount").text
    assert_no_browser_problems(except: /422/)
  end

  test "what isn't saved is never lost without asking" do
    visit edit_plan_url(Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29)))
    # Money that's expected back isn't spending that went over.
    left = owner.plans.sole.left(@here)
    fill_in "Amount in DKK: Unexpected", with: "500"
    fill_in "Amount in DKK: Eating out", with: "-100"
    assert_css ".plan-left__amount", text: (left - dkk(500_00) + dkk(730_00)).to_s
    fill_in "Amount in DKK: Buffer", with: "100"
    dismiss_confirm("Leave without saving your plan?") { click_on "Sign out" }
    assert_text "Not saved yet"

    offline { click_on "Save" and assert_text("Not saved yet") }
    dismiss_confirm("Leave without saving your plan?") { within("aside") { click_on "Rules" } }
    click_on "Save"
    assert_text "Saved."
    click_on "Change the plan"

    # Once they've said yes to deleting it, there's nothing more to ask.
    fill_in "Amount in DKK: Buffer", with: "200"
    accept_confirm("Delete this plan? Your payments stay as they are.") { click_on "Delete this plan" }
    assert_text "Deleted that plan."
  end

  test "what was chosen for the next plan stays after adding an expected payment" do
    owner.plans.create!(starts_on: PAYDAY - 20, ends_on: PAYDAY, accounts: [@here])
    visit new_plan_url
    uncheck "Here"
    click_on "Make a plan"
    assert_text "Choose at least one account"
    check "Abroad"
    fill_in "When's your next payday?", with: Date.new(2027, 1, 20)
    click_on "Expect a payment"
    within "dialog" do
      assert_field "When?", with: (PAYDAY - 1).iso8601
      fill_in "About how much?", with: "300"
      fill_in "Where, or what for?", with: "Example Vet"
      click_on "Add"
    end
    assert_text "You've already told me about Example Vet."
    assert_checked_field "Abroad"
    assert_unchecked_field "Here"
    assert_field "When's your next payday?", with: "2027-01-20"
    click_on "Make a plan"
    assert_text "Here's what I expect."
    plan = owner.plans.newest_first.first
    assert_equal [[@abroad], Date.new(2027, 1, 20)], [plan.accounts.to_a, plan.ends_on]
    assert_no_browser_problems except: /422/
  end

  private

  def offline
    page.driver.browser.network_conditions = {offline: true, latency: 0, throughput: 0}
    yield
    sleep 0.5
  ensure
    page.driver.browser.delete_network_conditions
  end

  def dkk(minor_units) = Money.new(minor_units:, currency: "DKK")

  def gbp(minor_units) = Money.new(minor_units:, currency: "GBP")

  # Kroner come second, as the accounts are in the order of their currencies.
  def assert_left(here, abroad)
    {"Here" => here, "Abroad" => abroad}.each { |name, money| assert_css ".plan-left__account", text: /Spare in #{name}\s*#{Regexp.escape(money.to_s)}\z/ }
  end
end
