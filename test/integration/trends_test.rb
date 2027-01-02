require "test_helper"

class TrendsPageTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include PlanHelpers
  include ConnectedAppHelpers

  setup do
    sign_in_as_owner
    travel_to PAYDAY.noon
  end

  test "it says when there's nothing to compare yet" do
    get trends_url
    assert_select ".klods-empty-state", /nothing to compare yet/
    pay(add_account(opened_on: Date.new(2026, 12, 1)), "10", "Example Shop", Date.current)
    get trends_url
    assert_select ".klods-empty-state", /nothing to compare yet/
    assert_select "main h2", 0
  end

  test "it says when nothing has been spent yet this month" do
    account = add_account(opened_on: Date.new(2024, 12, 1))
    pay(account, "100", "Example Café", days { |date| date.day == 1 })
    pay(account, "50", "Example Café", days { |date| date.day == 3 })
    travel_to Date.new(2027, 1, 1).noon
    sign_in_as_owner
    get trends_url
    assert_select "#so-far + p", "You haven't spent anything yet, which is about 100kr less than usual by the 1st."
  end

  test "it shows what changed, new prices and the charts" do
    add_example_accounts
    pay(@here, "100", "Example Café", days { |date| date.day == 3 && date < Date.new(2026, 11, 1) }, category: "Eating out")
    pay(@here, "300", "Example Café", Date.new(2026, 11, 3), category: "Eating out")
    pay(@here, "149", "Example Phones", days { |date| date.day == 5 && date < Date.new(2026, 10, 1) })
    pay(@here, "169", "Example Phones", days { |date| date.day == 5 && date > Date.new(2026, 10, 1) })
    earn(@here, "2000", "Example Company", working_month_ends)

    get trends_url
    assert_equal ["This month so far", "What changed in November 2026", "Bills with a new price", "Money in and out", "Each category"], css_select("main h2").map(&:text)
    assert_select "#so-far + p", "You've spent 169kr by now, which is about 80kr less than usual by the 30th."
    assert_select "main section:has(#changes) p", "469kr went out, about 220kr more than the usual 249kr."
    assert_select "main li", /Eating out\s+300\.00kr\s+About 200kr more than the usual 100kr\s+Biggest: Example Café, 300\.00kr\s+100kr in November 2025/
    assert_select "main li", /Example Phones\s+Was 149\.00kr, went up to 169\.00kr on Mon 5 Oct 2026\. That's 240\.00kr more per year\s+169\.00kr/
    assert_select ".klods-column-chart a", 12
    assert_select ".klods-column-chart a[href=?]", movements_path(month: "2026-11"), /November 2026: 2,000\.00kr in, 469\.00kr out/
    assert_select ".tiles--charts a", 2
    assert_select "a[rel=next]", 0

    get trends_url(month: "2026-09")
    assert_select "#changes", "What changed in September 2026"
    assert_select "main p", "Every category was about the same as usual."
    assert_select ".klods-prose:has(#changes) + .klods-pagination a[rel=next][href=?]", trends_path(currency: "DKK", month: "2026-10", anchor: "changes"), "Oct"
    get trends_url(month: "nonsense", currency: "nonsense")
    assert_select "#changes", "What changed in November 2026"
  end

  test "a bill that costs less went down" do
    add_example_accounts
    pay(@here, "169", "Example Phones", days { |date| date.day == 5 && date < Date.new(2026, 10, 1) })
    pay(@here, "149", "Example Phones", days { |date| date.day == 5 && date > Date.new(2026, 10, 1) })
    get trends_url
    assert_select "main li", /Was 169\.00kr, went down to 149\.00kr on Mon 5 Oct 2026\. That's 240\.00kr less per year/
  end

  test "a bill that's different for the first time may have a new price, which isn't counted yet" do
    add_example_accounts
    pay(@here, "100", "Example Water", days { |date| date.day == 5 && date < Date.new(2026, 12, 1) })
    pay(@here, "130", "Example Water", Date.new(2026, 12, 5))
    get trends_url
    assert_select "main li", /Example Water\s+Usually 100\.00kr, but 130\.00kr on Sat 5 Dec 2026\. If it stays like that, it's 360\.00kr more per year\s+130\.00kr/
    assert_select "#prices + p", "Regular payments that cost something else than they used to."
    {"Example Phones" => %w[149 169], "Example Power" => %w[400 410]}.each do |name, (before, now)|
      pay(@here, before, name, days { |date| date.day == 5 && date < Date.new(2026, 10, 1) })
      pay(@here, now, name, days { |date| date.day == 5 && date > Date.new(2026, 10, 1) })
    end
    get trends_url
    assert_select "#prices + p", "Altogether, the ones I'm sure of cost 360.00kr more per year than they used to."
  end

  test "each currency has a page of its own" do
    add_example_accounts
    pay(@here, "100", "Example Shop", days { |date| date.day == 3 })
    pay(@abroad, "7", "Example Pub", days { |date| date.day == 3 && date > Date.new(2026, 1, 1) })
    get trends_url(currency: "GBP")
    assert_equal ["Danish kroner", "British pounds"], css_select(".klods-segmented a").map(&:text)
    assert_select ".klods-segmented a[aria-current]", "British pounds"
    assert_select "main section:has(#changes) p", "£7.00 went out, the same as usual."
    assert_no_match(/\d+kr/, css_select("main").text)
  end

  test "a month too early to compare says so, with a way back" do
    account = add_account(opened_on: Date.new(2026, 6, 1))
    pay(account, "100", "Example Shop", days(from: Date.new(2026, 6, 1)) { |date| date.day == 3 })
    get trends_url(month: "2026-07")
    assert_select ".muted-note", /can't say what was usual before July 2026/
    assert_select "a[href=?]", trends_path(currency: "DKK"), "See the latest month"
  end

  test "the tip about AI apps goes away with the rest of them" do
    get trends_url
    assert_select "details .klods-chat__line--you", TrendsHelper::ASKS.size
    owner.update!(ai_features: false)
    get trends_url
    assert_select ".klods-chat", 0
  end
end
