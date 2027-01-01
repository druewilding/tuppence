require "test_helper"

class TransfersTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    sign_in_as_owner
    @account = add_account
  end

  test "an empty page says what it looks for" do
    get transfers_url
    assert_response :success
    assert_select ".klods-empty-state", /haven't found any yet/
    assert_select ".mascot--asleep"
    owner.transfer_rules.create!(from_account: @account, to_account: add_account("Savings"), leaving_words: "a", arriving_words: "b", accepted: false)
    get transfers_url
    assert_select ".klods-empty-state:has(.mascot--happy)", /Nothing new to ask you about/
  end

  test "an answer about an account that isn't the owner's, or isn't there, does nothing" do
    category = owner.accounts.categories.first
    [category.id, 0, @account.id].each do |to|
      post transfers_url, params: {transfer: {from_account_id: @account.id, to_account_id: to, leaving_words: "a", arriving_words: "b", accepted: "true"}}
      assert_redirected_to transfers_url
      assert_match(/haven't done anything/, flash[:alert])
    end
    assert_equal 0, TransferRule.count
  end

  test "an answer can be undone when there's nothing to sort" do
    rule = owner.transfer_rules.create!(from_account: @account, to_account: add_account("Savings"), leaving_words: "a", arriving_words: "b", accepted: false)
    delete transfer_url(rule)
    assert_equal ["Undone.", nil], [flash[:notice], flash[:alert]]
    assert_equal 0, TransferRule.count
  end

  test "one added by hand can't be split" do
    transfer = add_movement("transfer", "50", account: @account, to_account_id: add_account("Savings").id)
    post split_movement_url(transfer)

    assert_redirected_to edit_movement_url(transfer)
    assert_equal "transfer", transfer.reload.kind
  end
end
