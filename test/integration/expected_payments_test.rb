require "test_helper"

class ExpectedPaymentsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup { sign_in_as_owner }

  test "it needs an account first" do
    get new_expected_payment_url
    assert_redirected_to new_account_url
  end

  test "adding, changing, removing and restoring one" do
    account = add_account
    get new_expected_payment_url
    assert_select "option[selected][value='#{account.id}']"
    post expected_payments_url, params: {expected_payment: {name: "", amount: "nonsense", account_id: account.id, category_id: "", paid_on: Date.current}}
    assert_response :unprocessable_content
    assert_select "input[value=nonsense]"
    post expected_payments_url, params: {expected_payment: {name: "Cecilie's", amount: "2.500", account_id: account.id, category_id: "", paid_on: Date.current}}
    assert_redirected_to expected_payments_url
    expected = owner.expected_payments.sole
    assert_equal 2500_00, expected.minor_units

    get edit_expected_payment_url(expected)
    patch expected_payment_url(expected), params: {expected_payment: {name: "Cecilie's", amount: "2400", account_id: account.id, category_id: "", paid_on: Date.current}}
    get root_url
    assert_select "aside #expected-count", "1"
    assert_select "main li", /Cecilie's.*2,400\.00kr/m

    delete expected_payment_url(expected)
    assert_not_predicate expected.reload, :waiting?
    get edit_expected_payment_url(expected)
    assert_redirected_to expected_payments_url
    follow_redirect!
    assert_select "#expected-count", 0
    assert_select "#removed"
    post restore_expected_payment_url(expected)
    assert_predicate expected.reload, :waiting?
  end

  test "a category that has gone since the form was opened" do
    account = add_account
    gone = owner.accounts.categories.find_by!(name: "Fun")
    gone.remove_category
    post expected_payments_url, params: {expected_payment: {name: "Example", amount: "5", account_id: account.id, category_id: gone.id, paid_on: Date.current}}
    assert_response :unprocessable_content
    assert_select "form", /isn't here any more/
  end

  test "one that's already here is ticked off straight away, and can be unticked" do
    account = add_account
    add_movement("spending", "192", account:, description: "Grand Teatret")
    post expected_payments_url, params: {expected_payment: {name: "Grand Teater", amount: "192", account_id: account.id, category_id: "", paid_on: Date.current}}
    assert_match(/already arrived/, flash[:notice])
    expected = owner.expected_payments.sole
    get expected_payments_url
    assert_select "#arrived"
    post untick_expected_payment_url(expected)
    assert_predicate expected.reload, :waiting?
  end

  test "the owner can say which payment it was" do
    account = add_account
    expected = owner.expected_payments.create!(name: "Cinema", amount: "192", account:, paid_on: Date.current)
    payment = add_movement("spending", "192", account:, description: "Example Screens")
    get expected_payments_url
    assert_select "#unsure"
    assert_select "button", "Yes, that's it"
    post tick_expected_payment_url(expected), params: {movement_id: 0}
    assert flash[:alert]
    post tick_expected_payment_url(expected), params: {movement_id: payment.id}
    assert_equal payment, expected.reload.movement
  end
end
