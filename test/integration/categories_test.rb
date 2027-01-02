require "test_helper"

class CategoriesTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup { sign_in_as_owner }

  test "a category's page shows it month by month, with a link to each" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    groceries = owner.accounts.categories.find_by!(name: "Groceries")
    account = add_account
    get category_url(groceries)
    assert_select ".klods-column-chart", 0
    add_movement("spending", "300", account:, category_id: groceries.id, date: Date.new(2026, 11, 3))
    add_movement("spending", "7", account:, category_id: groceries.id)

    get category_url(groceries, month: "2026-11")
    assert_select ".klods-column-chart a", 12
    assert_equal %w[0kr 100kr 200kr 300kr], css_select(".klods-chart__axis text").map(&:text)
    assert_select ".klods-column-chart a[aria-current][href=?]", category_path(groceries, month: "2026-11"), /November 2026: 300\.00kr/
    assert_select ".klods-column-chart a[aria-current]", 1
    assert_select ".category-history", /Average per month\s+27.27kr\s+Over 11 whole months\s+Most\s+300.00kr\s+November 2026/
    assert_select ".klods-chart__words", "December 2026 so far: 7.00kr"
    assert_select ".category-history h3", 0

    add_movement("spending", "4", account: add_account("Pounds", currency: "GBP"), category_id: groceries.id)
    get category_url(groceries)
    assert_equal ["In Danish kroner", "In British pounds"], css_select(".category-history h3").map(&:text)
  end

  test "adding, renaming and removing one" do
    post categories_url, params: {category: {name: "Yarn", kind: "spending", emoji: "🧶"}}
    assert_redirected_to categories_url
    yarn = owner.accounts.categories.find_by!(name: "Yarn")
    patch category_url(yarn), params: {category: {name: "Wool", kind: "income", emoji: "🐑"}}
    assert_redirected_to category_url(yarn)
    assert_equal ["Wool", "spending", "🐑"], yarn.reload.values_at(:name, :kind, :emoji)
    delete category_url(yarn)
    assert_redirected_to categories_url
    assert_not Account.exists?(yarn.id)
  end

  test "problems are shown next to what was typed" do
    post categories_url, params: {category: {name: "Fun", kind: "spending"}}
    assert_response :unprocessable_content
    assert_select "#category_name-error", /already used by another category/
    patch category_url(owner.accounts.categories.find_by!(name: "Health")), params: {category: {name: ""}}
    assert_response :unprocessable_content
    assert_select "h1", "Change Health"
  end

  test "accounts and the ledger's own can't be reached or made" do
    [add_account, owner.ledger_account("exchange")].each do |account|
      get category_url(account)
      assert_response :not_found
      delete category_url(account)
      assert_response :not_found
    end
    %w[exchange current].each do |kind|
      post categories_url, params: {category: {name: "Sneaky", kind:}}
      assert_response :unprocessable_content
    end
  end

  test "uncategorised money has a page, but can't be changed or removed" do
    uncategorised = owner.ledger_account("spending")
    tea = add_movement("spending", "5", account: add_account, description: "Tea")
    get category_url(uncategorised)
    assert_select "h1", /Uncategorised/
    assert_select "a[href='#{edit_movement_path(tea)}']"
    assert_select "a[href='#{edit_category_path(uncategorised)}']", false

    get edit_category_url(uncategorised)
    assert_response :not_found
    delete category_url(uncategorised)
    assert_response :not_found
  end

  test "each month has a chart of its spending, for each currency by itself" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    sign_in_as_owner
    here, abroad = add_account, add_account("Abroad", currency: "GBP")
    groceries, fun = %w[Groceries Fun].map { |name| owner.accounts.categories.find_by!(name:) }
    add_movement("spending", "300", account: here, category_id: groceries.id)
    add_movement("spending", "100", account: here)
    add_movement("spending", "7", account: abroad, category_id: groceries.id)
    add_movement("income", "20", account: here, category_id: fun.id)
    add_movement("spending", "55", account: here, category_id: fun.id, date: Date.new(2026, 11, 3))

    get categories_url
    assert_select "h2", "Where it went in December 2026"
    assert_select ".klods-segmented a[aria-current]", "Danish kroner"
    assert_select ".klods-donut", 1
    assert_select "[data-currency=DKK]" do
      assert_select ".klods-donut__slice", 2
      assert_select ".klods-donut .klods-stat__value", "380.00kr"
      assert_select ".klods-donut title", "Groceries: 300.00kr (75%)"
      assert_select ".chart-rows .klods-list__link[href=?]", category_path(groceries, month: "2026-12"), text: /Groceries.*300\.00kr.*75%/m
      assert_select "li", /Fun\s*-20\.00kr\s*Refunded/
    end
    assert_select ".tile[href=?]", category_path(groceries, month: "2026-12"), text: /Groceries\s+300\.00kr\s*\z/
    assert_select ".tile", text: /\S+\s+Bills\s*\z/, count: 1

    get categories_url(currency: "GBP")
    assert_select ".klods-segmented a[aria-current]", "British pounds"
    assert_select "[data-currency=GBP] .klods-donut a[href='#{category_path(groceries, month: "2026-12")}']"
    assert_select ".tile", text: /Groceries\s+£7\.00\s*\z/, count: 1
    assert_no_match(/\d+kr/, css_select("main").text)

    get categories_url(month: "2026-11")
    assert_select ".klods-donut", 1
    get categories_url(month: "2026-10", currency: "nonsense")
    assert_select ".klods-donut", 0
    assert_select "p", "Nothing went out in Danish kroner this month."
  end

  test "the month and the currency are chosen at the top, and one keeps the other" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    sign_in_as_owner
    here, abroad = add_account, add_account("Abroad", currency: "GBP")
    get categories_url
    assert_select ".klods-pagination, .klods-segmented", 0

    add_movement("spending", "9", account: here, date: Date.new(2026, 9, 3))
    add_movement("spending", "10", account: here, date: Date.new(2026, 11, 3))
    get categories_url
    assert_select ".klods-segmented", 0
    assert_select ".klods-pagination a", 1
    assert_select "main section:first-child .klods-pagination a[rel=prev][href=?]", categories_path(month: "2026-11"), "Nov"

    add_movement("spending", "7", account: abroad)
    get categories_url(month: "2026-11", currency: "GBP")
    assert_select ".klods-pagination__current", "November 2026"
    assert_select ".klods-pagination a[rel=prev][href=?]", categories_path(month: "2026-09", currency: "GBP"), "Sep"
    assert_select ".klods-pagination a[rel=next][href=?]", categories_path(month: "2026-12", currency: "GBP"), "Dec"
    assert_select ".klods-segmented a[href=?]", categories_path(month: "2026-11", currency: "DKK"), "Danish kroner"
    # There's nothing in pounds that month, but they can still be chosen.
    assert_select ".klods-segmented a[aria-current]", "British pounds"
    assert_select "p", "Nothing went out in British pounds this month."
  end

  test "the Money page leads to all of the categories in each currency" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    sign_in_as_owner
    here, abroad = add_account, add_account("Abroad", currency: "GBP")
    links = -> { css_select("main a").select { |link| link.text == "See them all" }.map { |link| [link["href"], link["aria-label"]] } }
    get categories_url(month: "2026-10")
    assert_select "p", "Nothing went out this month."

    # Only pounds went out that month, though there are more payments in kroner.
    2.times { add_movement("spending", "9", account: here) }
    add_movement("spending", "7", account: abroad, date: Date.new(2026, 11, 3))
    get movements_url(month: "2026-11")
    assert_equal [[categories_path(month: "2026-11", currency: "GBP"), nil]], links.call
    add_movement("spending", "7", account: abroad)
    get movements_url
    assert_equal [[categories_path(month: "2026-12", currency: "DKK"), "See them all in Danish kroner"], [categories_path(month: "2026-12", currency: "GBP"), "See them all in British pounds"]], links.call
  end

  test "a month from another year says which" do
    travel_to Time.zone.local(2026, 1, 20, 12)
    sign_in_as_owner
    add_movement("spending", "9", account: add_account(opened_on: Date.new(2025, 1, 1)), date: Date.new(2025, 12, 3))
    get categories_url
    assert_select ".klods-pagination a[rel=prev]", "Dec\u00a02025"
  end

  test "pages work when every category has been removed" do
    account = add_account
    owner.accounts.categories.each(&:remove_category)

    [categories_url, new_movement_url(account:), movements_url].each do |url|
      get url
      assert_response :success
    end
  end
end
