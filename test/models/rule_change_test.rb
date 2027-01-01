require "test_helper"

class RuleChangeTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup do
    @account = add_account
    @shop = add_movement("spending", "10", account: @account, description: "Example Shop")
    @trains = add_movement("spending", "20", account: @account, description: "Example Trains")
  end

  test "undoing what was added leaves things as they were before" do
    before = draft("example", "Groceries").tap { assert it.change({}) }
    change = add(draft("example trains", "Transport"), draft("example shop", "Shopping"))
    assert_equal %w[Shopping Transport], categories
    chosen = add_movement("spending", "5", account: @account, description: "Example Trains", category_id: category("Fun").id)

    assert_equal 2, change.undo
    assert_equal %w[Groceries Groceries], categories
    assert_equal [before], owner.category_rules.to_a
    assert_equal category("Fun"), chosen.reload.category
    assert_equal [0, false], [change.undo, change.undoable?]
    assert_ledger_balances
  end

  test "a rule the owner has changed is theirs, so undoing leaves it" do
    kept, gone = draft("example trains", "Transport"), draft("example shop", "Shopping")
    change = add(kept, gone)
    assert kept.change({})
    assert_equal change, kept.reload.rule_change
    assert kept.change(category: category("Travel"))
    assert_nil kept.reload.rule_change

    assert_equal 1, change.undo
    assert_equal [kept], owner.category_rules.to_a
    assert_equal [nil, "Travel"], categories
  end

  test "undoing a removal puts back what it can" do
    trains = draft("trains", "Transport", at_least_text: "15", currency: "DKK")
    change = add(trains, draft("shop", "Shopping"), draft("example", "Fun"))
    removal = RuleChange.remove(owner.category_rules.to_a, user: owner, app_name: "Example App")
    assert_equal [nil, nil], categories
    assert_not change.undoable?

    category("Fun").remove_category
    assert_equal 2, removal.undo
    assert_equal %w[Shopping Transport], categories
    back = owner.category_rules.find_by!(words: "trains")
    assert_equal [15_00, "DKK", change], [back.at_least_minor_units, back.currency, back.rule_change]
    assert_ledger_balances
  end

  test "a removal can still be undone once the rule in its way has gone" do
    draft("shop", "Groceries").change({})
    removal = RuleChange.remove(owner.category_rules.to_a, user: owner, app_name: "Example App")
    replacement = add(draft("shop", "Fun"))

    assert_nil removal.undo
    assert_match(/already a rule for “shop”/, removal.errors[:base].first)
    assert_predicate removal.reload, :undoable?
    assert_equal ["Fun", nil], categories

    replacement.undo
    assert_equal 1, removal.undo
    assert_equal ["Groceries", nil], categories
  end

  test "a rule that's put back wins and loses as it did before" do
    older = draft("example", "Groceries").tap { it.change({}) }
    # Just as long, so the newer one wins.
    draft("station", "Transport").change({})
    station = add_movement("spending", "5", account: @account, description: "Example Station")
    assert_equal category("Transport"), station.reload.category

    RuleChange.remove([older], user: owner, app_name: "Example App").undo
    assert_equal category("Transport"), station.reload.category
    assert CategoryRule.exists?(older.id)
  end

  test "rules can take each other's words, and give them back" do
    first, second = draft("example", "Groceries"), draft("trains", "Transport")
    add(first, second)
    second.words = "station"
    first.words = "trains"
    assert_nil RuleChange.change([first, second], user: owner, app_name: "Example App")
    assert_equal %w[example trains], owner.category_rules.order(:id).pluck(:words)

    first, second = owner.category_rules.order(:id).to_a
    second.words = "station"
    first.words = "trains"
    change = RuleChange.change([second, first], user: owner, app_name: "Example App")
    assert_equal [nil, "Groceries"], categories
    assert_equal 2, change.undo
    assert_equal %w[example trains], owner.category_rules.order(:id).pluck(:words)
    assert_equal %w[Groceries Groceries], categories
    # They're as the first app left them again, so that can be undone too.
    assert_equal 2, RuleChange.find_by!(kind: "added").undo
    assert_ledger_balances
  end

  test "a rule that goes back to a change that's been undone can still be undone" do
    shop, trains = draft("shop", "Groceries"), draft("trains", "Transport")
    added = add(shop, trains)
    shop.category = category("Fun")
    changed = RuleChange.change([shop], user: owner, app_name: "Example App")
    assert_equal 1, added.undo
    assert_not added.reload.undoable?
    assert_equal 1, changed.undo
    assert_predicate added.reload, :undoable?
    assert_includes owner.rule_changes.undoable, added

    # The same goes for one that was removed in between.
    removed = RuleChange.remove([shop.reload], user: owner, app_name: "Example App")
    added.update!(undone_at: Time.current)
    assert_equal 1, removed.undo
    assert_equal 1, added.reload.undo
    assert_equal [0, [nil, nil]], [CategoryRule.count, categories]
    assert_not added.undoable?
  end

  test "undoing a change leaves what the owner has changed since, or has no category to go back to" do
    shop, trains, example = draft("shop", "Groceries"), draft("trains", "Transport"), draft("example", "Travel")
    [shop, trains, example].each { it.change({}) }
    [shop, trains, example].each { it.category = category("Fun") }
    change = RuleChange.change([shop, trains, example], user: owner, app_name: "Example App")
    shop.reload.change(words: "shops")
    category("Transport").remove_category

    assert_equal 1, change.undo
    assert_equal %w[Fun Fun Travel], [shop, trains, example].map { it.reload.category.name }
    assert_not change.undoable?
  end

  test "a change that can't be undone yet changes nothing" do
    shop = draft("shop", "Groceries").tap { it.change({}) }
    shop.words = "example shop"
    change = RuleChange.change([shop], user: owner, app_name: "Example App")
    blocker = draft("shop", "Fun").tap { it.change({}) }
    assert_nil change.undo
    assert_match(/already a rule for “shop”/, change.errors[:base].first)
    assert_predicate change.reload, :undoable?
    blocker.remove
    assert_equal 1, change.undo
    assert_equal "shop", shop.reload.words
  end

  test "everything that can still be undone is shown, however old" do
    old = add(draft("shop", "Shopping"))
    undone = add(draft("trains", "Transport")).tap(&:undo)
    latest = add(draft("trains", "Travel"))
    assert_equal [latest, old], owner.rule_changes.worth_showing(1).to_a
    assert_equal [latest, undone, old], owner.rule_changes.worth_showing(2).to_a
  end

  test "nothing is added unless every rule is valid" do
    rules = [draft("shop", "Shopping"), draft("x", "Shopping")]
    assert_nil RuleChange.add(rules, user: owner, app_name: "Example App")
    assert_nil RuleChange.preview(rules, user: owner)
    assert_empty rules.first.errors
    assert_not_empty rules.last.errors
    assert_equal [0, 0, [nil, nil]], [CategoryRule.count, RuleChange.count, categories]
  end

  test "a preview is what adding would do" do
    draft("example", "Groceries").change({})
    rules = -> { [draft("example trains", "Transport"), draft("example shop", "Shopping")] }
    previewed = RuleChange.preview(rules.call, user: owner)
    assert_equal %w[Groceries Groceries], categories

    added = rules.call
    add(*added)
    assert_equal added.map { it.movements.ids }, previewed
    assert_equal [[@trains.id], [@shop.id]], previewed
  end

  private

  def category(name) = owner.accounts.categories.find_by!(name:)

  def draft(words, name, **) = owner.category_rules.new(words:, category: category(name), **)

  def add(*rules) = RuleChange.add(rules, user: owner, app_name: "Example App")

  # What the shop and the trains are in now.
  def categories = [@shop, @trains].map { it.reload.category }.map { it.name unless it.uncategorised? }
end
