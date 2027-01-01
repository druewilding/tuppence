require "test_helper"

class RulesTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    sign_in_as_owner
    @account = add_account
    @groceries = owner.accounts.categories.find_by!(name: "Groceries")
  end

  test "adding, changing and removing one" do
    milk = add_movement("spending", "12", account: @account, description: "Example Shop")
    get rules_url
    assert_select "button", "Make a rule"

    post rules_url, params: {rule: {words: "example", category_id: @groceries.id, at_least_text: "", at_most_text: ""}}
    assert_redirected_to rules_url
    assert_match(/sorted 1 payment\./, flash[:notice])
    rule = owner.category_rules.sole
    assert_equal @groceries, milk.reload.category
    get edit_movement_url(milk)
    assert_select "a[href='#{edit_rule_path(rule)}']"

    patch rule_url(rule), params: {rule: {words: "example", category_id: @groceries.id, at_least_text: "20", at_most_text: ""}}
    assert_match(/Nothing fits/, flash[:notice])
    assert_predicate milk.reload.category, :uncategorised?
    get rules_url
    assert_select "small", /20.00kr or more/

    delete rule_url(rule)
    assert_redirected_to rules_url
    assert_equal 0, CategoryRule.count
  end

  test "a preview saves nothing" do
    add_movement("spending", "12", account: @account, description: "Example Shop")
    post rules_url, params: {preview: "See what fits", rule: {words: "example", category_id: @groceries.id}}
    assert_response :success
    assert_select "#fits", "It would sort 1 payment"

    post rules_url, params: {start: true, rule: {words: "Example Shop"}}
    assert_select "#rule_words[value='Example Shop']"
    assert_select "#rule_category_id-error", false
    assert_equal 0, CategoryRule.count
  end

  test "a new rule sorts money both ways unless that's unticked, and older ones don't" do
    add_movement("spending", "30", account: @account, description: "Robin Example")
    add_movement("income", "20", account: @account, description: "Robin Example")
    get new_rule_url
    assert_select "#rule_money_in_too[checked]"
    assert_select "#rule_whole_words:not([checked])"
    details = {words: "robin", category_id: @groceries.id, whole_words: "1", money_in_too: "1"}
    post rules_url, params: {preview: "See what fits", rule: details}
    assert_equal ["1 payment in", "1 payment out"], css_select("#fits ~ *, .klods-list small").map { it.text[/1 payment (in|out)/] }.compact.uniq.sort

    post rules_url, params: {rule: details}
    rule = owner.category_rules.sole
    assert_equal [true, true, 2], [rule.money_in_too, rule.whole_words, rule.movements.count]
    get rules_url
    assert_select "small", /money in too · whole words only · 2 payments/

    patch rule_url(rule), params: {rule: details.merge(money_in_too: "0", whole_words: "0")}
    assert_equal [false, false, 1], [rule.reload.money_in_too, rule.whole_words, rule.movements.count]
    get edit_rule_url(rule)
    assert_select "#rule_money_in_too:not([checked])"
  end

  test "a form opened before a rule sorted the payment leaves the category alone" do
    shop = add_movement("spending", "12", account: @account, description: "Example Shop")
    get edit_movement_url(shop)
    assert_select "#movement_category_was[value='']"
    owner.category_rules.new(words: "example", category: @groceries).change({})

    details = {description: "Milk and bread", date: shop.date, account_id: @account.id, amount: "12", category_id: "", category_was: ""}
    patch movement_url(shop), params: {kind: "spending", movement: details}
    assert_redirected_to %r{/money}
    assert_equal ["Milk and bread", owner.ledger_account("spending")], [shop.reload.description, shop.category]
    assert_not shop.kept_from_rules?

    patch movement_url(shop), params: {kind: "spending", movement: details.merge(description: "Example Shop")}
    assert_equal @groceries, shop.reload.category
    patch movement_url(shop), params: {kind: "spending", movement: details.merge(description: "Example Shop", category_was: @groceries.id)}
    assert_equal [owner.ledger_account("spending"), true], [shop.reload.category, shop.kept_from_rules?]
  end

  test "only what a rule could sort is offered one" do
    shop = add_movement("spending", "12", account: @account, description: "Example Shop", category_id: @groceries.id)
    add_movement("income", "5", account: @account, description: "Refund", category_id: owner.ledger_account("spending").id)
    get rules_url
    assert_select "button", text: "Make a rule", count: 0

    shop.record(description: "Example Shop", date: shop.date, from: @account, to: owner.ledger_account("spending"), amount: Money.new(minor_units: 12_00, currency: "DKK"))
    get rules_url
    assert_select "button", text: "Make a rule", count: 0
    assert_equal 2, PayeeSummary.new(owner, uncategorised_only: true).payees.size
  end

  test "adding, changing and removing one for a type of shop" do
    cafe = add_movement("spending", "40", account: @account, description: "Example Café")
    details = {"credit_debit_indicator" => "DBIT", "creditor" => {"name" => "Example Café"}, "merchant_category_code" => "5814"}
    @account.bank_transactions.create!(date: cafe.date, minor_units: -40_00, details:, movement: cafe)
    get rules_url
    assert_select "button[aria-label='Make a rule for restaurants, cafés and bars']"

    get new_rule_url(shop_type: "")
    assert_select "#rule_words", false
    assert_select "#rule_category_id optgroup", 1
    post rules_url, params: {start: true, rule: {shop_type: "eating_out"}}
    assert_select "#rule_shop_type option[selected][value=eating_out]"
    post rules_url, params: {rule: {shop_type: "", category_id: @groceries.id}}
    assert_select "#rule_shop_type-error"

    post rules_url, params: {rule: {shop_type: "eating_out", category_id: @groceries.id, at_least_text: "", at_most_text: ""}}
    assert_match(/sorted 1 payment\./, flash[:notice])
    rule = owner.category_rules.sole
    get edit_movement_url(cafe)
    assert_select "p", /Your rule for restaurants, cafés and bars chose/

    patch rule_url(rule), params: {rule: {shop_type: "", category_id: @groceries.id}}
    assert_select "h1", "Change the rule for restaurants, cafés and bars"
    patch rule_url(rule), params: {rule: {shop_type: "bakeries", category_id: @groceries.id}}
    assert_predicate cafe.reload.category, :uncategorised?
    get rules_url
    assert_select "strong", "Bakeries"
    delete rule_url(rule)
    assert_equal "Removed your rule for bakeries.", flash[:notice]
  end

  test "rules are under their categories, and fold away once there are a lot" do
    fun = owner.accounts.categories.find_by!(name: "Fun")
    salary = owner.accounts.categories.find_by!(name: "Salary")
    add_movement("spending", "12", account: @account, description: "Shop 1")
    [@groceries, fun, salary].each_with_index { |category, index| owner.category_rules.new(words: "shop #{index}#{index}", category:).change({}) }
    owner.category_rules.new(words: "shop 1", category: @groceries).change({})
    get rules_url
    assert_equal ["Fun 1 rule, 0 payments", "Groceries 2 rules, 1 payment", "Salary 1 rule, 0 payments"], css_select(".group > summary .money-row__what").map { it.text.squish }
    assert_select ".group[open]", 3

    (RulesHelper::FEW - 3).times { |index| owner.category_rules.new(words: "place #{index}", category: fun).change({}) }
    get rules_url
    assert_select ".group", 3
    assert_select ".group[open]", 0
  end

  test "an AI app can help, once it's connected and allowed to" do
    get rules_url
    assert_select "details:not([open])", /connect it to me.*box about rules ticked.*Always put Example Shop in Groceries.*undo that\s+on this page/m
    make_token(scopes: "tuppence:read tuppence:rules")
    get rules_url
    assert_select "details .klods-chat__line--you", RulesHelper::ASKS.size
    assert_select "details a[href=?]", connect_path, 0
  end

  test "only the first few names are shown, with the rest folded away" do
    6.times { |index| add_movement("spending", "12", account: @account, description: "Shop #{index}") }
    get rules_url
    assert_select "details.klods-details--button", 0
    assert_select "button", text: "Make a rule", count: 6
    add_movement("spending", "12", account: @account, description: "Shop 6")
    get rules_url
    assert_select "details.klods-details--button:not([open]) summary", "Show the other 2"
    assert_select "details.klods-details--button li", 2
    assert_select "button", text: "Make a rule", count: 7
  end

  test "the amounts are folded away until they matter" do
    get new_rule_url
    assert_select "details:not([open]) #rule_at_least_text"
    post rules_url, params: {rule: {words: "shop", category_id: @groceries.id, at_least_text: "lots"}}
    assert_select "details[open] #rule_at_least_text-error"
    owner.category_rules.new(words: "shop", category: @groceries, currency: "DKK", at_most_text: "20").change({})
    get edit_rule_url(owner.category_rules.sole)
    assert_select "details[open] #rule_at_most_text"
  end

  test "problems are shown next to what was typed" do
    post rules_url, params: {rule: {words: "x", category_id: @account.id, at_least_text: "lots"}}
    assert_response :unprocessable_content
    %w[words category_id at_least_text].each { |field| assert_select "#rule_#{field}-error" }
  end

  test "a second rule for the same thing leads to the first one" do
    first = owner.category_rules.new(words: "example crafts", category: @groceries).tap { it.change({}) }
    post rules_url, params: {rule: {words: "Example Crafts", category_id: @groceries.id}}
    assert_response :unprocessable_content
    assert_select "#rule_words-error", /already has a rule/
    assert_select ".klods-alert", /It puts payments in Groceries, but only for money out\./
    assert_select ".klods-alert a[href=?]", edit_rule_path(first), "Change that rule"
  end

  test "currencies are only asked about when there are several" do
    get new_rule_url
    assert_select "#rule_currency", false
    add_account("Pounds", currency: "GBP")
    get new_rule_url
    assert_select "#rule_currency option", 2
  end

  test "undoing what an app did says what happened" do
    owner.category_rules.new(words: "shop", category: @groceries).change({})
    travel_category = owner.accounts.categories.find_by!(name: "Travel")
    owner.category_rules.new(words: "hotel", category: travel_category).change({})
    removal = RuleChange.remove(owner.category_rules.to_a, user: owner, app_name: "Example App")
    travel_category.remove_category
    blocker = owner.category_rules.new(words: "shop", category: @groceries).tap { it.change({}) }

    delete rule_change_url(removal)
    assert_match(/already a rule for “shop”/, flash[:alert])
    follow_redirect!
    assert_select "button", "Undo…"

    blocker.remove
    delete rule_change_url(removal)
    assert_equal "Undone. I've put back 1 rule. 1 rule couldn't go back, as the category has gone.", flash[:notice]
  end

  test "words and amounts stay out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal ["[FILTERED]"], filter.filter("rule" => {"words" => "a", "at_least_text" => "1", "at_most_text" => "2"})["rule"].values.uniq
  end
end
