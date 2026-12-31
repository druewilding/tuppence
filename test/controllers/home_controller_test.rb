require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include PlanHelpers

  setup { sign_in_as_owner }

  test "shows the home page in the klods layout" do
    get root_url

    assert_response :success
    assert_select "title", text: "Tuppence"
    assert_select "h1#hello"
    assert_select "header.klods-header"
    assert_select "main.klods-content"
    assert_equal %w[Home Plan Accounts Trends], css_select("nav.bottom-menu a").map { it.text.strip }
    assert_select ".hero a", 0
  end

  test "the menu and the front page say which version it is" do
    get root_url
    assert_match(/\A\d+\.\d+\.\d+\z/, Rails.configuration.x.version)
    assert_select ".menu a[href=?]", SidebarHelper::RELEASES, text: "v#{Rails.configuration.x.version}"

    delete sign_out_path
    get root_url
    assert_select "footer a[href=?]", SidebarHelper::RELEASES, text: "v#{Rails.configuration.x.version}"
  end

  test "each amount until payday is one link, to its category or to the plan if that's been removed" do
    travel_to PAYDAY.noon
    account = add_account("Here", starting_balance: "1000")
    get root_url
    assert_select ".hero a[href=?]", new_plan_path, text: "Make a plan"

    plan = Plan.start(owner, account_ids: [account.id], ends_on: Date.new(2027, 1, 29))
    plan.lines.destroy_all
    category = owner.accounts.categories.first
    plan.lines.create!(kind: "category", account:, category:, name: category.name, amount: "300")

    get root_url

    assert_select ".hero a[href=?]", plan_path(plan), text: "See your plan"
    assert_select ".klods-list__link:has(.bar-row)" do |(row, *others)|
      assert_empty others
      assert_equal category_path(category), row["href"]
      assert_equal category.name, row.at_css("strong").text
      assert_empty row.css("a, details")
    end

    name = category.name
    category.remove_category
    get root_url

    assert_select ".klods-list__link:has(.bar-row)" do |(row)|
      assert_equal plan_path(plan), row["href"]
      assert_equal name, row.at_css("strong").text
    end
  end

  test "it can go on a phone's home screen" do
    get root_url
    assert_select "link[rel=manifest]" do |(link)|
      manifest = JSON.parse(Rails.public_path.join(link["href"].delete_prefix("/")).read)
      assert_equal "Tuppence", manifest["name"]
      manifest["icons"].each { |icon| assert_path_exists Rails.public_path.join(icon["src"].delete_prefix("/")) }
    end
  end

  test "loads nothing from other sites" do
    # Links only load something once the owner follows them.
    get root_url

    assert_no_match %r{(src|href)="(https?:)?//}, response.body.gsub(/<a [^>]*>/, "")
    assert_no_match(/https?:/, css_select("script[type=importmap]").text)
  end

  test "only allows the browser to load things from Tuppence" do
    get root_url

    policy = response.headers["Content-Security-Policy"]
    assert_includes policy, "default-src 'none'"
    assert_match(/script-src 'self' 'nonce-[^']+'(;|$)/, policy)
    assert_match(/style-src 'self' 'nonce-[^']+'(;|$)/, policy)
    assert_no_match(/unsafe|https:|\*/, policy)
  end

  test "each response gets its own nonce" do
    nonces = 2.times.map do
      get root_url
      response.headers["Content-Security-Policy"][/nonce-([^']+)/, 1]
    end

    assert_not_equal(*nonces)
  end

  test "asks about one payment to sort, or several" do
    account = add_account
    add_movement("spending", "10", account:)
    get root_url
    assert_select "a[href=?]", to_sort_index_path, text: /1 payment to sort\s+Tell me what it was/
    add_movement("spending", "10", account:)
    get root_url
    assert_select "a[href=?]", to_sort_index_path, text: /2 payments to sort\s+Tell me what they were/
  end

  test "it shows one thing from the Trends page, with a link to the rest" do
    travel_to PAYDAY.noon
    add_example_accounts
    pay(@here, "100", "Example Café", days { |date| date.day == 3 }, category: "Eating out")
    get root_url
    assert_no_match(/What's different/, response.body)

    pay(@here, "250", "Example Café", Date.new(2026, 11, 20), category: "Eating out")
    travel_to Date.new(2026, 12, 8).noon
    get root_url
    assert_select "h2", "What's different"
    assert_select "small", /What changed most in November 2026/
    assert_select ".klods-list__link[href=?]", category_path(owner.accounts.categories.find_by!(name: "Eating out"), month: "2026-11"), /About 250kr more than the usual 100kr/
    assert_select "a[href=?]", trends_path(currency: "DKK"), text: "See more trends"

    pay(@here, "500", "Example Café", Date.new(2026, 12, 4), category: "Eating out")
    travel_to Date.new(2026, 12, 12).noon
    get root_url
    assert_select ".klods-list__link[href=?]", trends_path(currency: "DKK", anchor: "so-far"), /You've spent 600kr by now, which is about 500kr more than usual by the 12th\./ do
      assert_select "svg .pace__usual"
    end
  end

  test "a bill with a new price is on the home page while it's news" do
    travel_to Date.new(2026, 12, 10).noon
    add_example_accounts
    pay(@here, "149", "Example Phones", days { |date| date.day == 5 && date < Date.new(2026, 11, 1) })
    pay(@here, "169", "Example Phones", days { |date| date.day == 5 && date > Date.new(2026, 11, 1) })
    get root_url
    assert_select ".klods-list__link[href^='/shops/']", /Example Phones\s+Was 149\.00kr, went up to 169\.00kr on Thu 5 Nov 2026/
  end
end
