require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include PlanHelpers

  setup { sign_in_as_owner }

  test "it shows how full the buckets are, once there are some" do
    sign_in_as_owner
    account = add_account(starting_balance: "1000")
    get root_url
    assert_select ".bucket-glance", 0
    (Overview::BUCKETS + 1).times { |index| owner.buckets.create!(name: "Bucket #{index}", goal: Money.new(minor_units: 400_00, currency: "DKK")).entries.create!(account:, minor_units: 100_00, name: "Put in", made_on: Date.current) }
    owner.buckets.find_by!(name: "Bucket 1").update!(goal: nil)
    get root_url
    assert_select ".overview a.bucket-glance", Overview::BUCKETS
    assert_select ".bucket-glance", /Bucket 0\s+25%/
    assert_select ".bucket-glance", /Bucket 1\s+100kr/
    assert_select "a[href=?]", buckets_path, text: "See all buckets"
  end

  test "shows the home page in the klods layout" do
    get root_url

    assert_response :success
    assert_select "title", text: "Tuppence"
    assert_select "h1#hello"
    assert_select "header.klods-header"
    assert_select "main.klods-content"
    assert_equal %w[Home Plan Accounts Trends], css_select("nav.klods-bottom-nav a").map { it.text.strip }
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

  test "it's time for the next plan from payday until there is one, and not before" do
    account = add_account(starting_balance: "1000")
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    plan.lines.destroy_all
    at = ->(time) {
      travel_to time
      sign_in_as_owner
      get root_url
    }
    at.call plan.ends_on.noon - 1.day
    assert_select ".hero a[href=?]", plan_path(plan), text: "See your plan"
    assert_select "a[href=?]", new_plan_path, 0

    at.call plan.ends_on.noon
    assert_select ".hero", /Payday is today! Once your pay is here/
    assert_select ".hero a[href=?]", new_plan_path, text: "Make your next plan"
    assert_select "main li", /Make your next plan/

    # Money that's missing matters more, and the next plan is still a click away.
    line = plan.lines.create!(kind: "bill", name: "Rent", amount: "1200", account:)
    get root_url
    assert_select ".hero", /200\.00kr short in/
    assert_select ".hero a[href=?]", new_plan_path
    line.destroy!

    at.call plan.ends_on.noon + 3.days
    assert_select ".hero", /Your plan finished on #{plan.ends_on.to_fs(:day)}/
    assert_select "main li", /Make your next plan/

    following = Plan.start(owner, account_ids: [account.id], ends_on: 30.days.from_now.to_date)
    get root_url
    assert_select ".hero a[href=?]", plan_path(following), text: "See your plan"
    assert_select "a[href=?]", new_plan_path, 0
  end

  test "it can go on a phone's home screen" do
    get root_url
    assert_select "link[rel=manifest]" do |(link)|
      manifest = JSON.parse(Rails.public_path.join(link["href"].delete_prefix("/")).read)
      assert_equal "Tuppence", manifest["name"]
      manifest["icons"].each { |icon| assert_path_exists Rails.public_path.join(icon["src"].delete_prefix("/")) }
    end
  end

  test "the bar at the bottom of an Android phone is left to follow light or dark" do
    # Chrome paints it with the manifest's theme_color, which can only be one colour. Without one,
    # it follows the phone. The page's own theme-color tags still colour the bar at the top.
    manifest = JSON.parse(Rails.public_path.join("tuppence.webmanifest").read)
    assert_not_includes manifest, "theme_color"

    get root_url
    assert_select "meta[name=theme-color][media*=light]"
    assert_select "meta[name=theme-color][media*=dark]"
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

  test "it shows this month's spending beside what's usual, once there's enough to compare it with" do
    travel_to PAYDAY.noon
    account = add_account("New", opened_on: Date.new(2026, 10, 1))
    pay(account, "100", "Example Café", days { |date| date.day == 3 && date >= Date.new(2026, 10, 1) })
    get root_url
    assert_select "h2", text: "Trends", count: 0

    account.update!(opened_on: Date.new(2026, 9, 1))
    pay(account, "100", "Example Café", Date.new(2026, 9, 3))
    get root_url
    assert_select ".overview__column:last-child h2:first-of-type", "Trends"
    assert_select "a[href=?]", trends_path(currency: "DKK"), text: "See more trends"
    assert_select ".klods-list__link[href=?]", trends_path(currency: "DKK", anchor: "so-far"), /You've spent 100kr by now, which is about what's usual by the 30th\./ do
      assert_select ".klods-line-chart__line--dashed"
    end
    assert_no_match(/new price|per year/, css_select("main").text)
  end

  test "a bill with a new price is there too, while it's news" do
    travel_to Date.new(2026, 12, 18).noon
    add_example_accounts
    pay(@here, "149", "Example Phones", days { |date| date.day == 5 && date < Date.new(2026, 11, 1) })
    pay(@here, "169", "Example Phones", days { |date| date.day == 5 && date > Date.new(2026, 11, 1) })
    get root_url
    assert_select ".klods-line-chart__line--dashed"
    assert_select ".klods-list__link[href^='/shops/']", /Example Phones\s+Was 149\.00kr, went up to 169\.00kr on Thu 5 Nov 2026/

    # It had been paid twice by 5 December.
    travel_to Date.new(2026, 12, 19).noon
    get root_url
    assert_select ".klods-line-chart__line--dashed"
    assert_select ".klods-list__link[href^='/shops/']", 0
  end
end
