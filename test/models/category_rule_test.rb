require "test_helper"

class CategoryRuleTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup do
    @bank = ExampleBank.new
    @account = add_account
    connect_bank(@bank).bank_accounts.sole.use_account(@account.id)
  end

  test "a rule sorts old payments and new ones, and no balance changes" do
    fetch bank_payment("-50.00", "Example Shop 12"), bank_payment("-20.00", "Another Shop")
    balance = @account.balance
    add_rule("example shop", "Groceries")
    fetch bank_payment("-60.00", "EXAMPLE SHOP 99")

    assert_equal({"Example Shop 12" => "Groceries", "Another Shop" => nil, "EXAMPLE SHOP 99" => "Groceries"}, sorted)
    assert_equal balance.minor_units - 60_00, @account.balance.minor_units
    assert_ledger_balances
  end

  test "it finds words however banks write them, but only from the start of a word" do
    {
      "føtex" => ["FØTEX HERLEV", "F?TEX HERLEV", "FOETEX", "1202 F±TEX FOOD", "Forretning: FOETEX"],
      "F?TEX" => ["FØTEX", "F?TEX", "FOETEX"],
      "FOETEX" => ["FØTEX HERLEV", "F?TEX HERLEV", "FOETEX"],
      "kaerlighed på" => ["KÆRLIGHED PAA", "K?RLIGHED P?"],
      "bog & idé" => ["BOG & ID?, VALBY", "BOG&IDE", "Bog & Idé"],
      "7-eleven" => ["7 Eleven B105", "DSB 7-ELEVEN FL"],
      "coop 365" => ["Coop365 Somewhere"],
      "DSB" => ["DK-NOTA00001 DSB APP", "DSB/12345678"]
    }.each do |words, names|
      rule = CategoryRule.new(words:, category: category("Groceries"))
      names.each { |name| assert rule.fits?(payment(name)), "#{words} should fit #{name}" }
      assert_not rule.fits?(payment("Another Shop"))
    end
    assert_not CategoryRule.new(words: "rema", category: category("Groceries")).fits?(payment("Cinderema"))
  end

  test "the rule with the longest words wins, whichever came first" do
    fetch bank_payment("-30.00", "Trains App"), bank_payment("-25.00", "Trains Coffee Shop")
    cafe = add_rule("trains coffee", "Eating out")
    add_rule("trains", "Transport")
    assert_equal({"Trains App" => "Transport", "Trains Coffee Shop" => "Eating out"}, sorted)

    cafe.remove
    assert_equal({"Trains App" => "Transport", "Trains Coffee Shop" => "Transport"}, sorted)
    assert_ledger_balances
  end

  test "a type of shop sorts every card payment there, but a rule with words always wins" do
    fetch bank_payment("-90.00", "Example Bistro", merchant_category_code: "5812"), bank_payment("-40.00", "No Such Bar", merchant_category_code: "5813"),
      bank_payment("-30.00", "Example Supermarket", merchant_category_code: "5411"), bank_payment("-20.00", "Bistro Without a Code"),
      bank_payment("90.00", "Example Bistro refund", merchant_category_code: "5812")
    type = add_type_rule("eating_out", "Eating out")
    expected = {"Example Bistro" => "Eating out", "No Such Bar" => "Eating out", "Example Supermarket" => nil, "Bistro Without a Code" => nil, "Example Bistro refund" => nil}
    assert_equal expected, sorted

    named = add_rule("no", "Fun")
    dear = add_type_rule("eating_out", "Presents", at_least_text: "50", currency: "DKK")
    assert_equal expected.merge("Example Bistro" => "Presents", "No Such Bar" => "Fun"), sorted

    [named, dear].each(&:remove)
    assert_equal expected, sorted
    type.remove
    assert_empty sorted.values.compact
    assert_ledger_balances
  end

  test "a rule for a type of shop needs a real type, no words and a category for money out" do
    add_type_rule("eating_out", "Eating out")
    unseen = owner.accounts.create!(kind: "unseen", name: "Elsewhere")
    {
      shop_type: [{shop_type: ""}, {shop_type: "yachts"}, {shop_type: "eating_out"}],
      words: [{words: "example"}],
      category_id: [{category_id: category("Gifts").id}, {category_id: unseen.id}]
    }.each do |field, attempts|
      attempts.each do |details|
        rule = owner.category_rules.new({shop_type: "bakeries", category_id: category("Groceries").id}.merge(details))
        assert_not rule.change({}), details.inspect
        assert_equal [field], rule.errors.attribute_names, details.inspect
      end
    end
  end

  test "amounts tell things at the same place apart" do
    fetch bank_payment("-24.00", "Trains A"), bank_payment("-1000.00", "Trains B"), bank_payment("-999.99", "Trains C")
    add_rule("trains", "Transport")
    add_rule("trains", "Bills", at_least_text: "1.000", currency: "DKK")

    assert_equal({"Trains A" => "Transport", "Trains B" => "Bills", "Trains C" => "Transport"}, sorted)
  end

  test "it never changes what the owner has sorted, even back to nothing" do
    fetch bank_payment("-10.00", "Example Shop A"), bank_payment("-20.00", "Example Shop B"), bank_payment("-30.00", "Example Shop C")
    choose("Example Shop A", "Presents")
    rule = add_rule("example", "Groceries")
    choose("Example Shop B", "Fun")
    choose("Example Shop C", nil)
    expected = {"Example Shop A" => "Presents", "Example Shop B" => "Fun", "Example Shop C" => nil}
    assert_equal expected, sorted

    assert rule.change(words: "example shop")
    fetch
    assert_equal expected, sorted
    rule.remove
    assert_equal expected, sorted
  end

  test "changing a rule moves what it sorted, and keeps the owner's names" do
    fetch bank_payment("-10.00", "Example Shop")
    rule = add_rule("example", "Groceries")
    movement = owner.movements.by_hand.sole
    record(movement, category("Groceries"), description: "Birthday cake")
    assert_equal rule, movement.reload.category_rule

    assert rule.change(category_id: category("Presents").id)
    assert_equal({"Birthday cake" => "Presents"}, sorted)
    assert rule.change(words: "something else")
    assert_equal({"Birthday cake" => nil}, sorted)
  end

  test "money in only fits a category for money in" do
    fetch bank_payment("100.00", "Example Shop"), bank_payment("-40.00", "Example Shop")
    add_rule("example", "Groceries")
    assert_equal [[nil, "income"], ["Groceries", "spending"]], owner.movements.by_hand.map { |movement| [(movement.category.name unless movement.category.uncategorised?), movement.kind] }.sort_by(&:last)

    add_rule("example", "Gifts")
    assert_equal %w[Gifts Groceries], sorted_categories
  end

  test "one rule can sort money both ways, and what comes back is a refund" do
    fetch bank_payment("-300.00", "Robin Example"), bank_payment("200.00", "Robin Example")
    balance = @account.balance
    rule = add_rule("robin", "Fun")
    assert_equal 1, rule.movements.count

    assert rule.change(money_in_too: true)
    assert_equal %w[Fun Fun], sorted_categories
    assert_predicate owner.movements.find_by!(kind: "income"), :refund?
    assert_equal "100.00kr", MoneyMonth.new(owner, start: owner.movements.by_hand.first.date).by_category("spending").sole.last.to_s
    assert_equal balance, @account.balance
    assert_ledger_balances

    # One that's made for money in wins, however it came about, but only for money in.
    gifts = add_rule("robin", "Gifts")
    assert_equal %w[Fun Gifts], sorted_categories
    gifts.remove
    assert_equal %w[Fun Fun], sorted_categories
    assert rule.change(money_in_too: false)
    assert_equal 1, rule.movements.count
    assert_ledger_balances
  end

  test "a rule made for money in beats one with amounts that's for both ways" do
    fetch bank_payment("200.00", "Robin Example")
    add_rule("robin", "Gifts")
    add_rule("robin", "Fun", money_in_too: true, at_least_text: "1", currency: "DKK")
    assert_equal %w[Gifts], sorted_categories
  end

  test "money in too makes no difference to a category for money in" do
    fetch bank_payment("-300.00", "Robin Example"), bank_payment("200.00", "Robin Example")
    rule = add_rule("robin", "Gifts", money_in_too: true)
    assert_not rule.both_ways?
    assert_equal "income", rule.movements.sole.kind
  end

  test "a type of shop can sort refunds too" do
    fetch bank_payment("90.00", "Example Bistro refund", merchant_category_code: "5812")
    add_type_rule("eating_out", "Eating out", money_in_too: true)
    assert_equal({"Example Bistro refund" => "Eating out"}, sorted)
  end

  test "whole words don't fit the start of a longer one" do
    {
      "H&M" => [["H&M", "HM DK0801", "H & M, Somewhere", "HM0801"], ["Hms Example", "Hmong Café"]],
      "bar" => [["Juice Bar", "BAR/123", "Bar's", "Which Bar?", "BAR-CAFE"], ["Barber", "Baråben", "BAR?BEN", "BAR±BEN"]],
      "coop 365" => [["Coop365", "Coop 365 Somewhere"], ["Coop 3650", "Coop 365discount", "Coop 365?BEN"]],
      "føtex" => [["F?TEX HERLEV", "FOETEX"], ["Føtexen"]]
    }.each do |words, (fitting, others)|
      rule = CategoryRule.new(words:, whole_words: true, category: category("Groceries"))
      fitting.each { |name| assert rule.fits?(payment(name)), "#{words} should fit #{name}" }
      others.each { |name| assert_not rule.fits?(payment(name)), "#{words} shouldn't fit #{name}" }
    end
  end

  test "removing a category takes its rules, and what they sorted goes to the next that fits" do
    fetch bank_payment("-10.00", "Example Shop"), bank_payment("-10.00", "Example Cinema")
    add_rule("example", "Shopping")
    add_rule("example cinema", "Fun")
    category("Fun").remove_category

    assert_equal({"Example Shop" => "Shopping", "Example Cinema" => "Shopping"}, sorted)
    category("Shopping").remove_category
    assert_equal({"Example Shop" => nil, "Example Cinema" => nil}, sorted)
    assert_equal 0, CategoryRule.count
    assert_ledger_balances
  end

  test "removing a category lets go of money in that its rule had sorted, but not of the owner's refunds" do
    fetch bank_payment("-300.00", "Robin Example"), bank_payment("200.00", "Robin Example"), bank_payment("50.00", "Example Shop")
    add_rule("robin", "Fun", money_in_too: true)
    refund = owner.movements.find_by!(description: "Example Shop")
    assert refund.record(description: refund.description, date: refund.date, from: category("Fun"), to: @account, amount: refund.money_entries.sole.money)
    category("Fun").remove_category

    assert_equal [200_00, 300_00], Movement.waiting_for_rules(owner).map { |movement| movement.money_entries.sole.minor_units.abs }.sort
    assert_predicate refund.reload, :refund?
    add_rule("robin", "Shopping", money_in_too: true)
    assert_equal 2, owner.category_rules.sole.movements.count
    assert_ledger_balances
  end

  test "what a rule sorted can still be joined into a transfer, however late the other end is" do
    savings = add_account("Savings")
    connection = owner.bank_connections.sole
    connection.bank_accounts.create!(uid: "uid-2", identification_hash: "savings", label: "Savings", currency: "DKK", kind: "savings").use_account(savings.id)
    fetch bank_payment("-500.00", "To Savings")
    add_rule("to savings", "Home")
    arrival = ExampleBank.new.tap { |bank| bank.payments = [bank_payment("500.00", "From Everyday")] }
    BankFetch.new(savings.reload.bank_account, source: arrival).call

    suggestion = TransferFinder.new(owner).suggestions.sole
    transfer_rule = owner.transfer_rules.create!(accepted: true, **%i[from_account_id to_account_id leaving_words arriving_words].zip(suggestion.key).to_h)
    assert_equal 1, TransferFinder.new(owner).join
    transfer = owner.movements.by_hand.sole
    assert_equal ["transfer", nil], [transfer.kind, transfer.category_rule]

    assert transfer_rule.undo
    assert_equal({"To Savings" => "Home", "From Everyday" => nil}, sorted)
    assert_ledger_balances
  end

  test "splitting a transfer keeps the rules away from what the owner had kept from them" do
    savings = add_account("Savings")
    fetch bank_payment("-500.00", "To Savings")
    out = owner.movements.by_hand.sole
    into = add_movement("income", "500", account: savings, description: "Pocket money")
    savings.bank_transactions.create!(date: into.date, minor_units: 500_00, details: bank_payment("500.00", "From Everyday"), movement: into)
    add_rule("from everyday", "Gifts")
    assert into.reload.record(description: "Pocket money", date: into.date, from: owner.ledger_account("income"), to: savings, amount: Money.new(minor_units: 500_00, currency: "DKK"))
    assert_predicate into, :kept_from_rules?
    rule = owner.transfer_rules.create!(from_account: @account, to_account: savings, leaving_words: "to savings", arriving_words: "from everyday", accepted: true)

    assert out.join(into, rule:)
    assert out.reload.split
    CategorySorter.new(owner).call
    assert_equal [false, true], [out, owner.movements.find_by!(kind: "income")].map { |movement| movement.reload.kept_from_rules }
    assert_equal({"To Savings" => nil, "Pocket money" => nil}, sorted)
  end

  test "the rules remember that the owner emptied a category they'd chosen themselves" do
    fetch bank_payment("-10.00", "Example Shop")
    add_rule("example", "Groceries")
    choose("Example Shop", "Fun")
    choose("Example Shop", nil)
    fetch
    assert_equal({"Example Shop" => nil}, sorted)

    choose("Example Shop", "Fun")
    assert_not owner.movements.by_hand.sole.kept_from_rules?
  end

  test "payments added by hand are sorted straight away" do
    add_rule("example", "Groceries")
    movement = add_movement("spending", "10", account: @account, description: "Example Shop")
    assert_equal category("Groceries"), movement.category
    assert_equal category("Fun"), add_movement("spending", "10", account: @account, description: "Example Shop", category_id: category("Fun").id).category
  end

  test "a payment with only a number goes by the bank's name for it" do
    fetch bank_payment("-10.00", "00000000006789")
    movement = owner.movements.by_hand.sole
    name = movement.description
    record(movement, owner.ledger_account("spending"), description: "Rent")
    add_rule(name, "Home")

    assert_equal({"Rent" => "Home"}, sorted)
  end

  test "a preview shows what would happen and changes nothing" do
    fetch bank_payment("-10.00", "Example Shop"), bank_payment("-30.00", "Example Shop"), bank_payment("-5.00", "Example Cinema")
    add_rule("example cinema", "Fun")
    before = sorted
    match = CategorySorter.new(owner).preview(owner.category_rules.new(words: "example", category: category("Shopping"))).sole

    assert_equal ["Example Shop", 2, "10.00kr", "30.00kr"], [match.name, match.count, match.smallest.to_s, match.largest.to_s]
    assert_equal before, sorted
  end

  test "rules that don't make sense aren't saved" do
    add_rule("example", "Groceries")
    exchange = owner.ledger_account("exchange")
    {
      words: [{words: ""}, {words: "a"}, {words: "??"}, {words: "Example"}],
      category_id: [{category_id: nil}, {category_id: @account.id}, {category_id: exchange.id}, {category_id: owner.ledger_account("spending").id}],
      at_least_text: [{at_least_text: "lots", currency: "DKK"}, {at_least_text: "-5", currency: "DKK"}],
      at_most_text: [{at_least_text: "10", at_most_text: "5", currency: "DKK"}],
      currency: [{at_least_text: "10"}, {at_least_text: "10", currency: "XXX"}]
    }.each do |field, attempts|
      attempts.each do |details|
        rule = owner.category_rules.new({words: "new", category_id: category("Groceries").id}.merge(details))
        assert_not rule.change({}), details.inspect
        assert_includes rule.errors.attribute_names, field, details.inspect
      end
    end
    assert_equal 1, CategoryRule.count
  end

  test "amounts can be taken away again" do
    rule = add_rule("trains", "Bills", at_least_text: "900", currency: "DKK")
    assert_equal "900.00", rule.reload.at_least_text
    assert CategoryRule.find(rule.id).change(at_least_text: "", at_most_text: "", currency: "DKK")
    assert_equal [nil, nil, nil], CategoryRule.find(rule.id).then { |plain| [plain.currency, plain.at_least, plain.at_most] }
  end

  test "payments with the same name are only compared with a rule once" do
    5.times { add_movement("spending", "10", account: @account, description: "Example Shop") }
    add_movement("spending", "500", account: @account, description: "Example Shop")
    rule = owner.category_rules.new(words: "example", category: category("Groceries"), currency: "DKK", at_most_text: "100")
    assert rule.change({})
    assert_equal 5, rule.movements.count

    compared = []
    sorter = CategorySorter.new(owner)
    sorter.define_singleton_method(:with_words) { |words, rules| compared.push(words) && super(words, rules) }
    assert_equal 5, sorter.tally[rule.id].size
    assert_equal ["Example Shop"], compared
  end

  private

  def fetch(*payments)
    @bank.payments += payments
    BankFetch.new(@account.reload.bank_account, source: @bank).call
  end

  def add_rule(words, name, **)
    owner.category_rules.new(words:, category: category(name), **).tap { |rule| assert rule.change({}), rule.errors.full_messages.to_sentence }
  end

  def add_type_rule(shop_type, name, **)
    owner.category_rules.new(shop_type:, category: category(name), **).tap { |rule| assert rule.change({}), rule.errors.full_messages.to_sentence }
  end

  def category(name) = owner.accounts.categories.find_by!(name:)

  def payment(name) = CategorySorter::Payment.new(movement_id: 1, kind: "spending", category_id: 1, rule_id: nil, words: name, shop_type: nil, name:, date: Date.current, money: Money.new(minor_units: -5_00, currency: "DKK"))

  def choose(description, name)
    movement = owner.movements.find_by!(description:)
    record(movement, name ? category(name) : owner.ledger_account("spending"))
  end

  def record(movement, to, description: movement.description)
    assert movement.record(description:, date: movement.date, from: @account, to:, amount: movement.money_entries.sole.money.abs)
  end

  def sorted
    owner.movements.reload.by_hand.order(:id).to_h { |movement| [movement.description, (movement.category.name unless movement.category.uncategorised?)] }
  end

  def sorted_categories = owner.movements.reload.by_hand.map { |movement| movement.category.name }.sort
end
