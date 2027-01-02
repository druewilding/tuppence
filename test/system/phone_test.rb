require "application_system_test_case"

# Every page has to fit a small phone, with the longest names and amounts that are likely.
class PhoneTest < ApplicationSystemTestCase
  include LedgerHelpers
  include PlanHelpers

  test "every page fits, in light and dark" do
    travel_to PAYDAY.noon
    account = add_account("Somewhere for a rainy day", opened_on: 1.year.ago.to_date, starting_balance: "1234567.89", starred: true)
    abroad = add_account("Abroad", currency: "GBP", opened_on: 1.year.ago.to_date, starting_balance: "-98765.43")
    pay(account, "12345.67", "The Example Parcel Shop And Post Office", days { |date| date.day == 5 && date > 6.months.ago })
    pay(account, "4321", "ImaginaryShopWithoutAnySpacesInItsName", [Date.yesterday, Date.current], category: nil)
    pay(account, "123456.78", "ImaginaryInsuranceWithoutAnySpacesInItsName", [3, 6, 9].map { |back| Date.new(2027, 1, 20) << back })
    move(account, abroad, "9000", [40.days.ago.to_date, 10.days.ago.to_date], arriving: "1000")
    plan = Plan.start(owner, account_ids: [account.id, abroad.id], ends_on: Date.new(2027, 1, 29))
    %w[4321 98765.43].each { |amount| owner.expected_payments.create!(name: "ImaginaryShopWithoutAnySpacesInItsName", amount:, account:, paid_on: Date.yesterday, made_by: "Claude") }
    owner.expected_payments.create!(name: "The Example Parcel Shop And Post Office", amount: "12000", account:, paid_on: Date.current).remove
    line = plan.lines.create!(kind: "other", name: "ImaginaryShopWithoutAnySpacesInItsName", minor_units: 98765_43, account:)
    line.minor_units = 1234567_89
    PlanChange.make(plan, app: make_token.connected_app, changed: [line])
    owner.accounts.create!(kind: "spending", name: "Somethingveryspecificwithoutanyspaces")
    unseen = owner.accounts.create!(kind: "unseen", name: "ImaginarySavingsWithoutAnySpacesInTheirName")
    owner.category_rules.new(words: "ImaginaryShopWithoutAnySpacesInItsName", category: owner.accounts.categories.find_by!(name: "Fun"), currency: "DKK", at_least_text: "1234567").change({})
    bucket = owner.buckets.create!(name: "ImaginaryPresentsWithoutAnySpacesInTheirName")
    bucket.amounts.create!(account:, minor_units: 12345_67)
    [account, abroad].each { |some| bucket.entries.create!(account: some, minor_units: 1234567_89, name: "Put in", made_on: Date.current) }
    plan.lines.create!(kind: "bucket", name: bucket.name, bucket:, account:, minor_units: 12345_67)
    app = make_token.connected_app
    SortingChange.make(app, [owner.movements.find_by!(description: "ImaginaryShopWithoutAnySpacesInItsName")].to_h { |movement| [movement.id, owner.accounts.find_by!(name: "Somethingveryspecificwithoutanyspaces")] })
    TransferChange.make(app, {[account.id, abroad.id, "ImaginaryShopWithoutAnySpacesInItsName", "ImaginarySavingsWithoutAnySpacesInTheirName"] => false})
    make_token(client_id: CLAUDE_CODE, scopes: "tuppence:read tuppence:rules tuppence:expected")
    sign_in_browser

    on_a_phone do
      [root_path, plan_path(plan), edit_plan_path(plan), new_plan_path, buckets_path, bucket_path(bucket), edit_bucket_path(bucket), new_bucket_path, new_bucket_move_path(bucket), expected_payments_path, new_expected_payment_path, movements_path, new_movement_path, edit_movement_path(owner.movements.last), to_sort_index_path,
        accounts_path, account_path(account), edit_account_path(account), new_account_path, categories_path, category_path(owner.accounts.categories.find_by!(name: "Bills")),
        shops_path, shops_path(order: "spent", period: "always"), shop_path(owner.movements.find_by!(description: "ImaginaryShopWithoutAnySpacesInItsName")),
        trends_path, trends_path(currency: "GBP"), bills_ahead_path, bills_ahead_path(currency: "GBP"), rules_path, new_rule_path, edit_rule_path(owner.category_rules.sole), transfers_path, unseen_account_path(unseen), connect_path, backups_path, settings_path, security_path, new_file_import_path].each do |path|
        visit path
        assert_selector "h1"
        page.execute_script("document.querySelectorAll('.klods-details--plain').forEach((details) => details.open = true)")
        assert_equal 360, page.evaluate_script("document.documentElement.scrollWidth"), "#{path} is too wide"
        assert_selector ".klods-bottom-nav [aria-current]", count: 1 unless path == root_path
      end
    end
  end

  test "months are only letters when there isn't room for their names" do
    travel_to PAYDAY.noon
    account = add_account("Everyday", opened_on: 2.years.ago.to_date)
    pay(account, "100", "Example Shop", days { |date| date.day == 5 })
    sign_in_browser
    path = shop_path(owner.movements.find_by!(description: "Example Shop"))

    visit path
    assert_selector ".klods-column-chart .klods-chart__item", text: /\ANov/
    on_a_phone do
      visit path
      assert_selector ".klods-column-chart .klods-chart__item", text: /\AN$/
      assert_no_selector ".klods-column-chart .klods-chart__item", text: "Nov"
    end
  end

  test "it follows the light or dark setting" do
    sign_in_browser
    visit root_url
    backgrounds = %w[light dark].map do |setting|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [{name: "prefers-color-scheme", value: setting}])
      page.evaluate_script("getComputedStyle(document.body).backgroundColor")
    end
    assert_equal ["rgb(245, 244, 232)", "rgb(18, 32, 26)"], backgrounds
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end
end
