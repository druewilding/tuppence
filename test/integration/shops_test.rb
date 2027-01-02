require "test_helper"

class ShopsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include ConnectedAppHelpers

  setup do
    sign_in_as_owner
    travel_to Time.zone.local(2026, 12, 30, 12)
    @account = add_account(opened_on: Date.new(2025, 1, 1))
  end

  test "shops are listed by how often or how much, as far back as the owner likes" do
    3.times { spend "10", "Corner Shop" }
    spend "500", "Sofa Shop", on: Date.new(2026, 7, 1)
    spend "9", "Old Shop", on: Date.new(2025, 2, 1)

    get shops_url
    assert_equal ["Corner Shop", "Sofa Shop"], shown
    assert_select ".klods-list > li", /Corner Shop\s+3 times in 12 months\s+30.00kr/
    get shops_url(order: "spent")
    assert_equal ["Sofa Shop", "Corner Shop"], shown
    assert_select ".klods-segmented a[aria-current]", 2
    get shops_url(order: "spent", period: "3-months")
    assert_equal ["Corner Shop"], shown
    get shops_url(period: "always")
    assert_equal 3, shown.size
    get shops_url(period: "nonsense", order: "nonsense")
    assert_equal 2, shown.size
  end

  test "how many times says how far back that goes, as a shop's own page has every payment" do
    spend "90", "Yearly Shop", on: Date.new(2026, 3, 11)
    spend "90", "Yearly Shop", on: Date.new(2025, 3, 12)
    spend "10", "Corner Shop"
    {"3-months" => ["Once in 3 months"], "12-months" => ["Once in 12 months"] * 2, "always" => ["2 times", "Once"]}.each do |period, words|
      get shops_url(period:)
      assert_equal words, css_select(".klods-list > li small").map { |small| small.text.strip }
    end
  end

  test "amounts in different currencies aren't compared" do
    pounds = add_account("Pounds", currency: "GBP")
    2.times { |i| spend "10", "Shop #{i}" }
    spend "90", "Shop 0", account: pounds
    get shops_url(order: "spent")
    assert_equal ["In Danish kroner", "In British pounds"], css_select(".shops h2").map(&:text)
    get shops_url
    assert_select ".shops h2", 0
    assert_select ".klods-list > li", /10.00kr\s+£90.00/
  end

  test "a shop's page has every payment, or one month of them" do
    first = spend "10", "Corner Shop", on: Date.new(2026, 11, 3)
    second = spend "30", "Corner Shop"
    second.update!(description: "Corner shop")
    [first, second].each do |movement|
      get shop_url(movement)
      assert_select "h1", /Corner shop/i
      assert_select "p", "You've paid 2 times since Tue 3 Nov 2026, and it's usually about 10.00kr."
      assert_select ".day .klods-list > li", 2
      assert_equal ["December 2026", "November 2026"], css_select(".day__name").map(&:text)
      assert_equal ["Today, Wed 30 Dec 2026", "Tue 3 Nov 2026"], css_select(".day strong").map(&:text)
    end
    assert_select ".klods-column-chart a[href=?]", shop_path(first, month: "2026-11", anchor: "payments")

    get shop_url(first, month: "2026-11")
    assert_select "#payments", "Payments in November 2026"
    assert_select ".day__name", 0
    assert_select ".day .klods-list > li", 1
    get shop_url(first, month: "2026-10")
    assert_select "p", "Nothing in or out this month."
  end

  test "a long list of payments has pages" do
    51.times { spend "10", "Corner Shop" }
    id = owner.movements.minimum(:id)
    get shop_url(id)
    assert_select ".day .klods-list > li", 50
    get shop_url(id, page: 2)
    assert_select ".day .klods-list > li", 1
    get shop_url(id, page: 99)
    assert_select ".klods-pagination__current", "Page 2 of 2"
    assert_select ".klods-pagination ~ .day"
  end

  test "a payment leads to its shop, if it's to one" do
    spending = spend "10", "Corner Shop"
    income = add_movement("income", "10", account: @account)
    get edit_movement_url(spending)
    assert_select "a[href=?]", shop_path(spending)
    get edit_movement_url(income)
    assert_select "a[href=?]", shop_path(income), 0
    [income.id, 0].each do |id|
      get shop_url(id)
      assert_redirected_to shops_url
    end
  end

  test "it says what to ask an AI app, and to connect one first" do
    get shops_url
    assert_select "details.klods-details .klods-chat__line--you", ShopsHelper::ASKS.size
    assert_select "details.klods-details a", "connect it to me"
    make_token(scopes: "tuppence:read")
    get shops_url
    assert_select "details.klods-details a", text: "connect it to me", count: 0
    assert_select "details.klods-details p", "Ask it something like:"
  end

  test "without any payments, it says so" do
    get shops_url
    assert_select ".klods-empty-state", /You haven't paid anyone in the last 12 months/
  end

  private

  def spend(amount, description, on: Date.current, account: @account) = add_movement("spending", amount, account:, description:, date: on)

  def shown = css_select(".shops .klods-list > li strong").map(&:text)
end
