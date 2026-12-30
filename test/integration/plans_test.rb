require "test_helper"

class PlansTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include PlanHelpers

  setup { sign_in_as_owner }

  test "there's nothing to plan with until there's an account" do
    get new_plan_url
    assert_redirected_to new_account_url
  end

  test "Plan goes to the current one, or makes a new one once that's over" do
    plan = start
    get plans_url
    assert_redirected_to plan_url(plan)

    travel_to 32.days.from_now
    sign_in_as_owner
    get plans_url
    assert_redirected_to new_plan_url
    follow_redirect!
    assert_select "a[href='#{plan_path(plan)}']"
    assert_select "input[type=checkbox][checked]", 1
  end

  test "Tuppence is happy when everything's paid, until the plan is over" do
    plan = start
    plan.lines.create!(kind: "bill", name: "Example Union", account: plan.accounts.first, amount: "10")
    get plan_url(plan)
    assert_select ".mascot--happy", 0
    plan.lines.update_all(paid: true)
    get plan_url(plan)
    assert_select ".feeling", /everything paid until payday/
    assert_select ".feeling .mascot--happy"

    travel_to 32.days.from_now
    sign_in_as_owner
    get plan_url(plan)
    assert_select ".feeling", 0
  end

  test "a plan says which app made it, if one did" do
    account = add_account
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    get plan_url(plan)
    assert_select "p", text: /made this plan for you/, count: 0
    plan.update!(made_by: "Claude")
    get plan_url(plan)
    assert_select "p", /Claude made this plan for you on/
  end

  test "a plan without accounts says so" do
    add_account
    post plans_url, params: {plan: {ends_on: 30.days.from_now.to_date, account_ids: [""]}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /at least one account/
  end

  test "things that have gone, or make no sense, are left out" do
    plan = start
    patch plan_url(plan), params: {do: "remove-999", plan: {ends_on: plan.ends_on, lines: {"999" => {amount: "5"}, plan.lines.first.id => "nonsense"}}}
    assert_redirected_to edit_plan_url(plan)
    patch plan_url(plan), params: {do: "remember-nonsense", plan: {ends_on: plan.ends_on}}
    assert_redirected_to edit_plan_url(plan)
    patch plan_url(plan), params: {plan: {ends_on: "never"}}
    assert_response :unprocessable_content
    assert_equal 3, plan.lines.count
  end

  test "a line can't be moved to another account, or another plan's line changed" do
    plan = start
    other = Plan.start(owner, account_ids: [add_account("Other").id], ends_on: 20.days.from_now.to_date)
    patch plan_url(plan), params: {plan: {ends_on: plan.ends_on, lines: {plan.lines.first.id => {account_id: other.accounts.sole.id, amount: "5"}, other.lines.first.id => {amount: "7"}}}}

    assert_equal [plan.accounts.sole.id, 5_00], plan.lines.reload.first.then { |line| [line.account_id, line.minor_units] }
    assert_equal 0, other.lines.reload.first.minor_units
  end

  test "a line can be taken out even if its amount makes no sense" do
    plan = start
    line = plan.lines.first
    patch plan_url(plan), params: {do: "remove-#{line.id}", plan: {ends_on: plan.ends_on, lines: {line.id => {amount: "lots"}}}}
    assert_redirected_to edit_plan_url(plan)
    assert_not PlanLine.exists?(line.id)
  end

  test "how many times stays on the page when something else needs another look" do
    plan = start
    line, other = plan.lines.first(2)
    line.update!(times: 5, repeats: true)
    patch plan_url(plan), params: {plan: {ends_on: plan.ends_on, lines: {line.id => {times: "", amount: "5"}, other.id => {amount: "lots"}}}}
    assert_response :unprocessable_content
    assert_select "input[name='plan[lines][#{line.id}][times]'][value='1']"
  end

  test "a new plan can be changed straight away, and saving shows how it's going" do
    account = add_account(starting_balance: "3100")
    post plans_url, params: {plan: {ends_on: 30.days.from_now.to_date, account_ids: [account.id]}}
    plan = owner.plans.sole
    assert_redirected_to edit_plan_url(plan)
    patch plan_url(plan), params: {do: "save", plan: {ends_on: plan.ends_on, added: {name: "Shoes", amount: "620", account_id: account.id}}}
    assert_redirected_to plan_url(plan)
    follow_redirect!
    assert_select "form.plan", false
    assert_select "p", /Day 1 of 31\. 30 days to go/
    assert_select ".doughnut__slice", 2
    assert_select ".plan-line", /Shoes/
  end

  test "a finished plan says how it turned out, and not what's left" do
    plan = start
    plan.lines.create!(account: plan.accounts.sole, kind: "other", name: "Shoes", minor_units: 620_00)
    travel_to 32.days.from_now
    sign_in_as_owner
    get plan_url(plan)
    assert_select "p", /This plan is finished/
    assert_select "h3", "I never saw these paid"
    assert_select ".doughnut", false
  end

  test "names and amounts stay out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    params = {"plan" => {"ends_on" => "2027-01-29", "lines" => {"1" => {"amount" => "5", "times" => "2"}}, "added" => {"name" => "Sam's present"}}}
    assert_no_match(/Sam|"5"|"2"/, filter.filter(params).to_json)
  end

  private

  def start = Plan.start(owner, account_ids: [add_account.id], ends_on: 30.days.from_now.to_date)
end
