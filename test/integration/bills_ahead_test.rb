require "test_helper"

class BillsAheadPageTest < ActionDispatch::IntegrationTest
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    sign_in_as_owner
    travel_to PAYDAY.noon
  end

  test "it says when there aren't any" do
    get bills_ahead_url
    assert_select ".klods-empty-state", /I don't know of any yet/
    assert_select "aside a[aria-current=page]", "Bills ahead"
    assert_select "main h3", 0
  end

  test "it lists them by month, with what they come to and the maybes" do
    add_example_accounts
    pay @here, "1200", "Example Car Tax", [Date.new(2025, 2, 3), Date.new(2026, 2, 3)]
    get bills_ahead_url
    assert_select "main h2", 0
    assert_select "main p", "These come to 1,200.00kr a year, which is about 100kr a month."

    pay @abroad, "9", "Example Storage", days { |date| date.day == 1 }
    pay @abroad, "80", "Example Insurance", Date.new(2026, 1, 20)
    get bills_ahead_url
    assert_equal ["In Danish kroner", "In British pounds"], css_select("main h2").map(&:text)
    assert_equal ["February 2027", "Maybe"], css_select("main h3").map(&:text)
    assert_select "main li a[href^='/shops/']", /Example Car Tax\s+About Wed 3 Feb 2027, every year\s+1,200\.00kr/
    assert_select "main li a[href^='/shops/']", /Example Insurance\s+Maybe about Wed 20 Jan 2027\. You paid it on Tue 20 Jan 2026\s+£80\.00/
    get css_select("main li a").first["href"]
    assert_response :success

    travel_to Date.new(2027, 2, 5).noon
    sign_in_as_owner
    get bills_ahead_url
    assert_select "main small", "Was due about Wed 3 Feb 2027, and I haven't seen it yet"
  end

  test "it says what one cost last time if that isn't what to expect" do
    add_example_accounts
    {Date.new(2026, 4, 15) => "1000", Date.new(2026, 7, 15) => "1200", Date.new(2026, 10, 15) => "1000"}.each { |day, amount| pay @here, amount, "Example Water", day }
    get bills_ahead_url
    assert_select "main li", /About Fri 15 Jan 2027, every quarter\. It was 1,000\.00kr last time\s+1,200\.00kr/
  end

  test "the home page mentions one before it's due, and says how it fits with the plan" do
    add_example_accounts
    pay @here, "1200", "Example Car Tax", [Date.new(2025, 2, 3), Date.new(2026, 2, 3)]
    get root_url
    assert_select "a[href='/bills-ahead']", text: /Example Car Tax is due about Wed 3 Feb 2027\s+It was 1,200\.00kr last time\.\z/

    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    get root_url
    assert_select "a[href='/bills-ahead'] small", "It was 1,200.00kr last time, and it's due after your plan ends."
    plan.update!(ends_on: Date.new(2027, 2, 26))
    get root_url
    assert_select "a[href='/bills-ahead'] small", "It was 1,200.00kr last time, and it isn't in your plan."
  end
end
