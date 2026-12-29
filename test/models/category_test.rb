require "test_helper"
require Rails.root.join("db/migrate/20261229233000_add_basic_categories")
require Rails.root.join("db/migrate/20261230060000_add_more_categories")

class CategoryTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup { @everyday = add_account(starting_balance: "1,000.00") }
  teardown { assert_ledger_balances }

  test "a new owner starts with a few, which stay removed" do
    assert_equal basic_categories, owner.accounts.categories.pluck(:name, :emoji).sort

    category("Fun").remove_category
    assert_not_includes User.find(owner.id).accounts.categories.pluck(:name), "Fun"
  end

  test "an owner from before categories gets the same ones" do
    add_movement("spending", "5", account: @everyday)
    owner.accounts.categories.delete_all
    owner.ledger_account("income").delete
    ActiveRecord::Migration.suppress_messages do
      2.times { AddBasicCategories.new.up }
      AddMoreCategories.new.up
    end

    assert_equal basic_categories, owner.accounts.categories.pluck(:name, :emoji).sort
    assert_equal 2, owner.accounts.any_category.count(&:uncategorised?)
    assert owner.accounts.any_category.all?(&:valid?)
  end

  test "an owner's own categories, and what's in Home and bills, are left alone" do
    %w[Home Bills Travel Crafts Cash].each { |name| category(name).remove_category }
    used = owner.accounts.create!(kind: "spending", name: "Home and bills")
    add_movement("spending", "5", account: @everyday, category_id: used.id)
    owner.accounts.create!(kind: "spending", name: "crafts", emoji: "🪡")
    ActiveRecord::Migration.suppress_messages { 2.times { AddMoreCategories.new.up } }

    names = owner.accounts.categories.where(kind: "spending").pluck(:name, :emoji).to_h
    assert_equal ["🏠", "🪡", "🧳", "💵"], names.values_at("Home and bills", "crafts", "Travel", "Cash")
    assert_empty names.keys & ["Home", "Bills", "Crafts"]
    assert_equal 1, used.entries.count
  end

  test "an emoji is one emoji, or left out" do
    fun = category("Fun")
    ["🎲", " 🍽️ ", "🇩🇰", "👩🏽‍🎨"].each do |emoji|
      assert fun.change(emoji:), emoji
      assert_equal emoji.strip, fun.reload.category_emoji
    end
    ["a", "7", "🎲🎲", "🎲 dice"].each { |emoji| assert_not category("Fun").change(emoji:), emoji }

    assert fun.change(emoji: "")
    assert_equal Account::ANY_EMOJI, fun.reload.category_emoji
    assert_equal Account::UNCATEGORISED_EMOJI, owner.ledger_account("spending").category_emoji
  end

  test "they're shared by accounts in any currency, which are never added together" do
    pounds = add_account("Pounds", currency: "GBP")
    add_movement("spending", "45", account: @everyday, category_id: category("Groceries").id)
    add_movement("spending", "5", account: @everyday, category_id: category("Groceries").id)
    add_movement("spending", "3", account: pounds, category_id: category("Groceries").id)
    add_movement("spending", "80", account: @everyday)
    add_movement("income", "10", account: @everyday, category_id: category("Gifts").id)
    month = MoneyMonth.new(owner)

    assert_equal [["Uncategorised spending", "80.00 DKK"], ["Groceries", "50.00 DKK"], ["Groceries", "3.00 GBP"]], named(month.by_category("spending"))
    assert_equal [["Gifts", "10.00 DKK"]], named(month.by_category("income"))
    assert_equal "130.00 DKK", month.totals["DKK"][:out].to_s
    groceries = MoneyMonth.new(owner, category: category("Groceries"))
    assert_equal 3, groceries.movements.size
    assert_equal [["Groceries", "50.00 DKK"], ["Groceries", "3.00 GBP"]], named(groceries.by_category("spending"))
  end

  test "removing one keeps what was in it, without a category" do
    coffee = add_movement("spending", "45", account: @everyday, category_id: category("Eating out").id)
    category("Eating out").remove_category

    assert coffee.reload.category.uncategorised?
    assert_equal "955.00 DKK", @everyday.balance.to_s
    assert_nil MovementForm.for(coffee).category_id
  end

  test "renaming one that's just been removed doesn't look like it worked" do
    stale = category("Fun")
    category("Fun").remove_category

    assert_raises(ActiveRecord::RecordNotFound) { stale.change(name: "Games") }
  end

  test "the uncategorised ones and accounts can't be removed as categories" do
    [owner.ledger_account("spending"), owner.ledger_account("exchange"), @everyday].each do |account|
      assert_raises(ArgumentError) { account.remove_category }
      assert Account.exists?(account.id)
    end
  end

  test "names are used once for each kind" do
    assert_not owner.accounts.new(kind: "spending", name: " groceries ").valid?
    assert_not owner.accounts.new(kind: "spending", name: "Uncategorised spending").valid?
    assert owner.accounts.new(kind: "income", name: "Groceries").valid?
    # An account can share a category's name.
    assert add_account("Groceries")
    # Only the ledger's own pair is left out of the list.
    odd = owner.accounts.create!(kind: "spending", name: "Uncategorised income")
    assert_includes owner.accounts.categories, odd
  end

  test "a movement's category can be changed, even in a closed account" do
    all = add_movement("spending", "1000", account: @everyday)
    assert @everyday.close
    form = MovementForm.for(Movement.find(all.id))
    form.category_id = category("Fun").id

    assert form.save
    assert_equal "Fun", all.reload.category.name
    assert_equal category("Fun").id, MovementForm.for(all).category_id
  end

  test "a category has to be there, and be for the right kind of movement" do
    [category("Salary").id, @everyday.id, owner.ledger_account("exchange").id, 0].each do |category_id|
      form = MovementForm.new(movement: owner.movements.new(kind: "spending"), date: Date.current, description: "Tea", account_id: @everyday.id, amount: "1", category_id:)
      assert_not form.save
      assert form.errors.include?(:category_id)
    end
  end

  test "a category removed while saving isn't used" do
    form = MovementForm.new(movement: owner.movements.new(kind: "spending"), date: Date.current, description: "Tea", account_id: @everyday.id, amount: "1", category_id: category("Fun").id)
    assert form.valid?
    category("Fun").remove_category

    assert_not form.save
    assert_match(/category isn't here any more/, form.errors[:base].sole)
    assert_not_includes form.categories.map(&:name), "Fun"
  end

  test "a refund comes off what was spent and isn't income" do
    add_movement("spending", "300", account: @everyday, category_id: category("Shopping").id)
    add_movement("spending", "50", account: @everyday, category_id: category("Groceries").id)
    refund = add_movement("income", "120", account: @everyday, category_id: category("Shopping").id)
    month = MoneyMonth.new(owner)

    assert refund.refund?
    assert_equal "770.00 DKK", @everyday.balance.to_s
    assert_equal [["Shopping", "180.00 DKK"], ["Groceries", "50.00 DKK"]], named(month.by_category("spending"))
    assert_empty month.by_category("income")
    assert_equal ["0.00 DKK", "230.00 DKK"], month.totals["DKK"].values_at(:in, :out).map(&:to_s)
  end

  test "a month can have more refunded than spent" do
    add_movement("spending", "50", account: @everyday, category_id: category("Groceries").id)
    add_movement("income", "120", account: @everyday, category_id: category("Shopping").id)
    month = MoneyMonth.new(owner)

    assert_equal [["Groceries", "50.00 DKK"], ["Shopping", "-120.00 DKK"]], named(month.by_category("spending"))
    assert_equal "-70.00 DKK", month.totals["DKK"][:out].to_s
  end

  test "a refund is still one after its category is removed and it's changed" do
    refund = add_movement("income", "120", account: @everyday, category_id: category("Shopping").id)
    category("Shopping").remove_category
    form = MovementForm.for(Movement.find(refund.id))
    form.description = "Coat sent back"

    assert form.save
    assert Movement.find(refund.id).refund?
    assert_equal "-120.00 DKK", MoneyMonth.new(owner).totals["DKK"][:out].to_s
  end

  test "money in can become a refund, and stop being one" do
    money = add_movement("income", "120", account: @everyday)
    assert_not money.refund?
    [[category("Shopping").id, true], [nil, false]].each do |category_id, refund|
      form = MovementForm.for(Movement.find(money.id))
      form.category_id = category_id
      assert form.save
      assert_equal refund, Movement.find(money.id).refund?
    end
  end

  private

  def basic_categories = Account::BASIC_CATEGORIES.values.flat_map(&:to_a).sort

  def category(name) = owner.accounts.categories.find_by!(name:)

  def named(rows) = rows.map { |category, money| [category.name, money.to_s] }
end
