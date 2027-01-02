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

  test "the tip about AI apps goes away with the rest of them" do
    get bills_ahead_url
    assert_select "details .klods-chat__line--you", BillsAheadHelper::ASKS.size
    owner.update!(ai_features: false)
    get bills_ahead_url
    assert_select ".klods-chat", 0
  end

  test "it lists them by month, with what they come to and the maybes" do
    add_example_accounts
    pay @here, "1200", "Example Car Tax", [Date.new(2025, 2, 3), Date.new(2026, 2, 3)]
    get bills_ahead_url
    assert_select ".klods-segmented", 0
    assert_select "main p", "These come to 1,200.00kr a year, which is about 100kr a month."

    pay @abroad, "9", "Example Storage", days { |date| date.day == 1 }
    pay @abroad, "80", "Example Insurance", Date.new(2026, 1, 20)
    get bills_ahead_url
    assert_equal ["Danish kroner", "British pounds"], css_select(".klods-segmented a").map(&:text)
    assert_select ".klods-segmented a[aria-current]", "Danish kroner"
    assert_equal ["February 2027"], css_select("main h3").map(&:text)
    assert_select "main li a[href^='/shops/']", /Example Car Tax\s+About Wed 3 Feb 2027, every year\s+1,200\.00kr/
    get css_select("main li a").first["href"]
    assert_response :success

    travel_to Date.new(2027, 2, 5).noon
    sign_in_as_owner
    get bills_ahead_url
    assert_select "main small", "Was due about Wed 3 Feb 2027, and I haven't seen it yet"
  end

  test "each currency has a page of its own, and the main one comes first" do
    add_example_accounts
    pay @here, "1200", "Example Car Tax", [Date.new(2025, 2, 3), Date.new(2026, 2, 3)]
    pay @abroad, "9", "Example Storage", days { |date| date.day == 1 }
    pay @abroad, "80", "Example Insurance", Date.new(2026, 1, 20)
    get bills_ahead_url(currency: "GBP")
    assert_select ".klods-segmented a[aria-current]", "British pounds"
    assert_equal ["Maybe"], css_select("main h3").map(&:text)
    assert_select "main li a[href^='/shops/']", /Example Insurance\s+Maybe about Wed 20 Jan 2027\. You paid it on Tue 20 Jan 2026\s+£80\.00/
    assert_no_match(/\d+kr/, css_select("main").text)

    get bills_ahead_url(currency: "nonsense")
    assert_select ".klods-segmented a[aria-current]", "Danish kroner"
    owner.update!(main_currency: "GBP")
    get bills_ahead_url
    assert_equal ["British pounds", "Danish kroner"], css_select(".klods-segmented a").map(&:text)
    assert_select ".klods-segmented a[aria-current]", "British pounds"
  end

  test "a chart shows each month, with links to the ones with bills in them" do
    add_example_accounts
    pay @here, "1200", "Example Car Tax", [Date.new(2025, 2, 3), Date.new(2026, 2, 3)]
    get bills_ahead_url
    assert_select ".klods-column-chart", 0

    pay @here, "900", "Example Union", [Date.new(2025, 9, 12), Date.new(2026, 9, 12)]
    get bills_ahead_url
    assert_equal ["#february-2027", "#september-2027"], css_select(".klods-column-chart a").map { |link| link["href"] }
    assert_equal ["December 2026: 0.00krDec", "January 2027: 0.00krJan2027"], css_select(".klods-column-chart li").first(2).map { |month| month.text.strip }
    assert_select "h3#february-2027", "February 2027"
    assert_select "h3#september-2027", "September 2027"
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
    assert_select "a[href=?]", bills_ahead_path(currency: "DKK"), text: /Example Car Tax is due about Wed 3 Feb 2027\s+It was 1,200\.00kr last time\.\z/

    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    get root_url
    assert_select "a[href=?] small", bills_ahead_path(currency: "DKK"), text: "It was 1,200.00kr last time, and it's due after your plan ends."
    plan.update!(ends_on: Date.new(2027, 2, 26))
    get root_url
    assert_select "a[href=?] small", bills_ahead_path(currency: "DKK"), text: "It was 1,200.00kr last time, and it isn't in your plan."
  end

  test "a bill that goes with the seasons says which one it goes by, also in a plan, and when its account isn't in the plan" do
    add_example_accounts
    %w[3700 5500 3700 2900 3700 6600 4200 3400].each_with_index { |amount, place| pay @here, amount, "Example Gardens", Date.new(2025, 1, 12) >> 3 * place }
    get bills_ahead_url
    assert_select "main li", /About Tue 12 Jan 2027, every quarter\. Same as in January 2026\s+3,700\.00kr/

    plan = Plan.start(owner, account_ids: [@abroad.id], ends_on: Date.new(2027, 1, 29))
    get root_url
    assert_select "a[href=?] small", bills_ahead_path(currency: "DKK"), text: "It was 3,700.00kr in January 2026, and it's paid from #{@here.name}, which isn't in your plan."
    plan.destroy!
    assert_equal "3,700.00kr", Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29)).lines.find_by!(name: "Example Gardens").money.to_s
  end
end
