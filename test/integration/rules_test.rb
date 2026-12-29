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
    assert_select "small", /20.00 DKK or more/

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

  test "problems are shown next to what was typed" do
    post rules_url, params: {rule: {words: "x", category_id: @account.id, at_least_text: "lots"}}
    assert_response :unprocessable_content
    %w[words category_id at_least_text].each { |field| assert_select "#rule_#{field}-error" }
  end

  test "currencies are only asked about when there are several" do
    get new_rule_url
    assert_select "#rule_currency", false
    add_account("Pounds", currency: "GBP")
    get new_rule_url
    assert_select "#rule_currency option", 2
  end

  test "words and amounts stay out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal ["[FILTERED]"], filter.filter("rule" => {"words" => "a", "at_least_text" => "1", "at_most_text" => "2"})["rule"].values.uniq
  end
end
