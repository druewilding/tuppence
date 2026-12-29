require "test_helper"

class UnseenAccountTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup do
    @account = add_account
    @other = owner.accounts.create!(kind: "unseen", name: "Zelda")
  end

  test "money both ways stops counting as spending and income, and no balance changes" do
    add_movement("income", "500", account: @account, description: "From Zelda")
    add_movement("spending", "120", account: @account, description: "To Zelda")
    add_movement("spending", "30", account: @account, description: "Example Shop")
    balance = @account.balance
    rule = add_rule("zelda", @other)
    assert_equal 2, rule.movements.count
    add_movement("spending", "5", account: @account, description: "To Zelda")

    assert_equal [0, 30_00], [totals[:in], totals[:out]].map(&:minor_units)
    assert_equal balance.minor_units - 5_00, @account.balance.minor_units
    assert_equal [["500.00 DKK", "125.00 DKK"]], @other.flows.map { |flow| [flow.came.to_s, flow.went.to_s] }
    assert_ledger_balances
  end

  test "currencies are kept apart" do
    pounds = add_account("Pounds", currency: "GBP")
    add_movement("spending", "10", account: @account, category_id: @other.id)
    add_movement("income", "3", account: pounds, category_id: @other.id)
    assert_equal [["0.00 DKK", "10.00 DKK"], ["3.00 GBP", "0.00 GBP"]], @other.flows.map { |flow| [flow.came.to_s, flow.went.to_s] }
  end

  test "removing it turns everything back, and other rules get another go" do
    into = add_movement("income", "500", account: @account, description: "From Zelda")
    out = add_movement("spending", "120", account: @account, description: "To Zelda")
    by_hand = add_movement("spending", "7", account: @account, description: "Lunch", category_id: @other.id)
    add_rule("zelda", @other)
    groceries = owner.accounts.categories.find_by!(name: "Groceries")
    add_rule("to", groceries)
    balance = @account.balance

    @other.reload.remove_category
    assert_equal [owner.ledger_account("income"), groceries, owner.ledger_account("spending")], [into, out, by_hand].map { |movement| movement.reload.category }
    assert_equal ["to"], owner.category_rules.pluck(:words)
    assert_equal balance, @account.balance
    assert_ledger_balances
  end

  test "what the owner sorted by hand is left alone" do
    gift = add_movement("spending", "50", account: @account, description: "To Zelda", category_id: owner.accounts.categories.find_by!(name: "Presents").id)
    add_rule("zelda", @other)
    assert_equal "Presents", gift.reload.category.name
  end

  test "the same words can't go to it and to a category" do
    add_rule("zelda", @other)
    %w[Groceries Salary].each do |name|
      assert_not owner.category_rules.new(words: "Zelda", category: owner.accounts.categories.find_by!(name:)).change({}), name
    end
  end

  test "names are used once, and it isn't one of the owner's accounts or categories" do
    assert_not owner.accounts.new(kind: "unseen", name: "zelda").valid?
    assert_not_includes owner.accounts.money, @other
    assert_not_includes owner.accounts.any_category, @other
    assert_equal "↔️", @other.category_emoji
  end

  test "what a rule put there can still be joined up if the other account is connected later" do
    savings = add_account("Savings")
    out = add_movement("spending", "500", account: @account, description: "To Savings")
    into = add_movement("income", "500", account: savings, description: "From Everyday")
    {out => [@account, "-500.00", "To Savings"], into => [savings, "500.00", "From Everyday"]}.each do |movement, (account, amount, name)|
      account.bank_transactions.create!(date: movement.date, minor_units: amount.to_i * 100, details: bank_payment(amount, name), movement:)
    end
    add_rule("to savings", @other)
    suggestion = TransferFinder.new(owner).suggestions.sole
    owner.transfer_rules.create!(accepted: true, **%i[from_account_id to_account_id leaving_words arriving_words].zip(suggestion.key).to_h)

    assert_equal 1, TransferFinder.new(owner).join
    assert_equal ["transfer", nil], [out.reload.kind, out.category]
    assert_empty @other.flows

    assert out.split
    assert_equal @other, out.reload.category
    assert_ledger_balances
  end

  private

  def add_rule(words, category) = owner.category_rules.new(words:, category:).tap { |rule| assert rule.change({}), rule.errors.full_messages.to_sentence }

  def totals = MoneyMonth.new(owner, start: Date.current.beginning_of_month).totals.fetch("DKK")
end
