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
    move(account, abroad, "9000", [40.days.ago.to_date, 10.days.ago.to_date], arriving: "1000")
    plan = Plan.start(owner, account_ids: [account.id, abroad.id], ends_on: Date.new(2027, 1, 29))
    %w[4321 98765.43].each { |amount| owner.expected_payments.create!(name: "ImaginaryShopWithoutAnySpacesInItsName", amount:, account:, paid_on: Date.yesterday, made_by: "Claude") }
    owner.expected_payments.create!(name: "The Example Parcel Shop And Post Office", amount: "12000", account:, paid_on: Date.current).remove
    line = plan.lines.create!(kind: "other", name: "ImaginaryShopWithoutAnySpacesInItsName", minor_units: 98765_43, account:)
    line.minor_units = 1234567_89
    PlanChange.make(plan, app: make_token.connected_app, changed: [line])
    sign_in_browser

    on_a_phone do
      [root_path, plan_path(plan), edit_plan_path(plan), new_plan_path, movements_path, expected_payments_path, new_expected_payment_path, movements_path, new_movement_path, edit_movement_path(owner.movements.last), to_sort_index_path,
        accounts_path, account_path(account), edit_account_path(account), new_account_path, categories_path, category_path(owner.accounts.categories.find_by!(name: "Bills")),
        rules_path, new_rule_path, transfers_path, connect_path, backups_path, security_path, new_file_import_path].each do |path|
        visit path
        assert_selector "h1"
        assert_equal 360, page.evaluate_script("document.documentElement.scrollWidth"), "#{path} is too wide"
      end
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
