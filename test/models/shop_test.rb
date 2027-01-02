require "test_helper"

class ShopTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 30, 12)
    @account = add_account
    @fun = owner.accounts.categories.find_by!(name: "Fun")
  end

  test "the same shop is one, whichever account and branch it was" do
    pounds = add_account("Pounds", currency: "GBP")
    from_bank "-10", "Example Shop 1234", merchant_category_code: "5411"
    from_bank "-30", "EXAMPLE SHOP 5678", merchant_category_code: "5411"
    add_movement("spending", "20", account: @account, description: "Example shop")
    add_movement("spending", "4", account: pounds, description: "Example Shop")
    add_movement("income", "5", account: @account, description: "Example shop", category_id: owner.ledger_account("spending").id)
    add_movement("spending", "7", account: @account, description: "Another")

    shop, other = Shop.all(owner)
    assert_equal 4, shop.count
    assert_equal ["55.00kr", "£4.00"], shop.spent.map(&:to_s)
    assert_equal ["20.00kr", "£4.00"], shop.usual.map(&:to_s)
    assert_equal 5, shop.movements.size
    assert_equal ["Another", 1], [other.name, other.count]
  end

  test "people are there too, with their names" do
    from_bank "-10", "Kim Example"
    assert_equal ["Kim Example"], names
  end

  test "payments the owner has named have a shop of their own, with any that the bank calls that" do
    5.times { from_bank "-10", "Online Payment" }
    from_bank "-7", "EXAMPLE CLOUD 1234", merchant_category_code: "5734"
    from_bank "-3", "Kim Example"
    named = owner.movements.where(description: "Online Payment").order(:id).first(4)
    named.zip(["Yarn box", "Example Cloud", "yarn BOX", "Example cloud"]).each { |payment, name| payment.give_own_name(name) }

    shops = Shop.all(owner).index_by { |shop| shop.name.downcase }
    assert_equal({"yarn box" => 2, "example cloud" => 3, "online payment" => 1, "kim example" => 1}, shops.transform_values(&:count).transform_keys { |name| name.delete_suffix(" 1234") })
    assert_equal ["Online Payment"], shops["yarn box"].bank_names
    assert_empty shops["kim example"].bank_names
    assert_equal 1 + 6, Shop.all(owner).sum(&:count)

    # They lead to each other.
    yarn = Shop.of(named.first)
    assert_equal ["20.00kr", []], [yarn.spent.sole.to_s, yarn.named]
    left = Shop.of(owner.movements.find_by!(description: "Online Payment"))
    assert_equal ["example cloud", "yarn box"], left.named.map { |shop| shop.name.downcase.delete_suffix(" 1234") }
    assert_equal yarn.id, left.named.last.id
    assert_equal yarn.id, left.during(Date.new(2026, 12, 1)..).named.last.id

    # Without the name, it's back where the bank has it.
    named.first(3).each { |payment| payment.reload.give_own_name(nil) }
    assert_equal 4, Shop.of(named.first).count
  end

  test "dates don't make another shop, but names and numbers do" do
    ["Rent November 2026", "Rent 12/2026", "Rent April", "April Example", "June Example", "Payment app 11112222", "Payment app 33334444"].each do |name|
      add_movement("spending", "10", account: @account, description: name)
    end
    assert_equal ["April Example", "June Example", "Payment app 11112222", "Payment app 33334444", "Rent April"], names.sort
    assert_equal 3, Shop.all(owner).first.count
  end

  test "people whose last name is a month are still themselves" do
    ["Kim May", "Kim June", "Kim", "Rent for May", "Rent for June 2026", "Garden 3 May", "Garden June 2026"].each do |name|
      add_movement("spending", "10", account: @account, description: name)
    end
    assert_equal ["Kim", "Kim June", "Kim May"], names.grep(/Kim/).sort
    assert_equal [2], Shop.all(owner).select { |shop| shop.name.start_with?("Rent") }.map(&:count)
  end

  test "a refund goes with its shop, even if it only has the name and another number" do
    from_bank "-50", "Example Shop 1234", merchant_category_code: "5411"
    from_bank "20", "Example Shop 5678"
    from_bank "-10", "Kim Example 1234"
    from_bank "5", "Kim Example 5678"

    shop = Shop.all(owner).find { |some| some.name.start_with?("Example") }
    assert_equal [2, 1, "30.00kr"], [shop.movements.size, shop.count, shop.spent.sole.to_s]
    assert_equal shop.id, Shop.of(owner.movements.find_by!(description: "Example Shop 5678")).id
    assert_equal ["Kim Example 1234", "Kim Example 5678"], names.grep(/Kim/).sort
  end

  test "a refund that the owner has named is missing from its shop, which says so" do
    from_bank "-50", "Example Shop 1234", merchant_category_code: "5411"
    from_bank "20", "Example Shop 5678"
    refund = owner.movements.find_by!(description: "Example Shop 5678")
    from_bank "-5", "Coat repair"
    refund.give_own_name("Coat repair")
    shop = Shop.of(owner.movements.find_by!(description: "Example Shop 1234"))
    assert_equal ["50.00kr", ["Coat repair"]], [shop.spent.sole.to_s, shop.named.map(&:name)]
  end

  test "income, transfers and accounts I can't see aren't spending" do
    unseen = owner.accounts.create!(kind: "unseen", name: "Elsewhere")
    add_movement("income", "100", account: @account, description: "Work")
    add_movement("spending", "50", account: @account, description: "Savings", category_id: unseen.id)
    add_movement("transfer", "50", account: @account, description: "Moved", to_account_id: add_account("Other").id)
    assert_empty names
    owner.movements.each { |movement| assert_nil Shop.of(movement) }

    add_movement("spending", "5", account: @account, description: "Work")
    shop = Shop.all(owner).sole
    assert_equal [["5.00kr"], ["100.00kr"]], [shop.spent, shop.came_in].map { |amounts| amounts.map(&:to_s) }
  end

  test "it keeps its id when only some of its payments count" do
    first = add_movement("spending", "5", account: @account, description: "Cinema", date: Date.new(2026, 1, 5), category_id: @fun.id)
    add_movement("spending", "8", account: @account, description: "Cinema", category_id: @fun.id)
    add_movement("spending", "8", account: @account, description: "Long ago", date: Date.new(2026, 1, 5))

    shop = Shop.all(owner, days: Date.new(2026, 12, 1)..).sole
    assert_equal [first.id, 1, @fun], [shop.id, shop.count, shop.category]
    assert_equal "13.00kr", Shop.of(first).spent.sole.to_s
    months = Shop.of(first).histories.sole.months
    assert_equal ["5.00kr", "8.00kr"], [months.first, months.last].map { |month| month.money.to_s }
  end

  private

  def names = Shop.all(owner).map(&:name)

  def from_bank(amount, name, **)
    details = bank_payment(amount, name, **)
    payment = BankPayment.new(details, "DKK")
    refund = {category_id: owner.ledger_account("spending").id} if payment.money.positive?
    movement = add_movement(refund ? "income" : "spending", payment.money.abs.to_plain_s, account: @account, description: payment.description, **refund.to_h)
    @account.bank_transactions.create!(movement:, date: payment.date, minor_units: payment.money.minor_units, details:)
  end
end
