require "test_helper"

class MissedBillsOnTheHomePageTest < ActionDispatch::IntegrationTest
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  test "the home page says when a regular payment hasn't come" do
    travel_to Date.new(2027, 1, 15).noon
    sign_in_as_owner
    here = add_account("Here", opened_on: Date.new(2026, 1, 1))
    pay here, "149", "Example Phones", (0..5).map { |back| Date.new(2026, 12, 5) << back }
    get root_url
    assert_select "strong", text: "I haven't seen Example Phones yet", count: 0

    pay here, "20", "Example Café", Date.new(2027, 1, 14)
    get root_url
    assert_select "a[href^='/shops/']", text: /I haven't seen Example Phones yet/ do
      assert_select "small", "It usually comes every month, and was due about Tue 5 Jan 2027. The last one was 149.00kr on Sat 5 Dec 2026. Have you stopped it?"
    end
    follow = css_select("a[href^='/shops/']").find { |link| link.text.include?("Example Phones") }["href"]
    get follow
    assert_response :success
  end
end
