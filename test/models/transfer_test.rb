require "test_helper"

class TransferTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  FRIDAY = Date.new(2026, 3, 6)

  setup do
    travel_to Time.zone.local(2026, 5, 20, 12)
    @bank = ExampleBank.new
    @bank.accounts = [ExampleBank.account("wages", uid: "wages"), ExampleBank.account("lunch", uid: "lunch")]
    @payments = {"wages" => [], "lunch" => []}
    payments = @payments
    @bank.define_singleton_method(:transactions) { |uid, from: nil, browser: {}| payments.fetch(uid).select { |payment| from.nil? || Date.parse(payment["booking_date"]) >= from }.reverse }
    connection = connect_bank(@bank)
    @wages, @lunch = %w[wages lunch].map do |uid|
      add_account(uid.capitalize, opened_on: Date.new(2026, 1, 1)).tap { |account| connection.bank_accounts.find_by!(uid:).use_account(account.id) }
    end
  end

  test "money that leaves on Fridays and arrives on Mondays is suggested once, and joined when accepted" do
    3.times { |week| send_money(FRIDAY + week.weeks) }
    fetch
    balances = [@wages.balance, @lunch.balance]
    suggestion = finder.suggestions.sole
    assert_equal [3, 3, 3], suggestion.pairs.map(&:days)
    assert_equal 6, owner.movements.where(kind: %w[spending income]).count

    assert_equal 3, accept(suggestion)
    assert_equal %w[transfer transfer transfer], owner.movements.by_hand.map(&:kind)
    assert_equal [FRIDAY, "Transfer"], owner.movements.by_hand.order(:date).first.then { |movement| [movement.date, movement.description] }
    assert_equal balances, [@wages.balance, @lunch.balance]
    assert_empty finder.suggestions
    assert_ledger_balances
  end

  test "bank holidays make it slower" do
    send_money(Date.new(2026, 4, 1), arrives: Date.new(2026, 4, 7))
    send_money(Date.new(2026, 4, 10), arrives: Date.new(2026, 4, 13))
    fetch

    assert_equal [6, 3], finder.suggestions.sole.pairs.sort_by { |pair| pair.leaving.date }.map(&:days)
  end

  test "it isn't mixed up with the week before, and too far apart isn't a pair" do
    send_money(FRIDAY, arrives: nil)
    send_money(FRIDAY + 7)
    fetch
    accept(finder.suggestions.sole)

    assert_equal FRIDAY + 7, owner.movements.find_by!(kind: "transfer").date
    assert_equal [FRIDAY], finder.one_sided.map(&:date)
  end

  test "new ones are joined after a fetch, whichever end arrives first, and aren't fetched twice" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    send_money(FRIDAY + 7, arrives: nil)
    fetch
    assert_equal 1, finder.one_sided.size

    @payments["lunch"] << bank_payment("500.00", "From Wages", on: FRIDAY + 10)
    2.times { fetch }
    assert_equal 2, owner.movements.by_hand.count
    assert_equal ["transfer"], owner.movements.by_hand.map(&:kind).uniq
    assert_empty finder.one_sided
    assert_equal ["-1,000.00kr", "1,000.00kr"], [@wages, @lunch].map { |account| account.balance.to_s }
  end

  test "one whose other account is closed isn't waiting for anything" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    send_money(FRIDAY + 7, arrives: nil)
    fetch
    assert_equal 1, finder.one_sided.size
    assert_equal 1, TransferFinder.waiting_for_other_side(owner).size
    @lunch.update!(closed_on: Date.current)
    assert_empty finder.one_sided
    assert_empty TransferFinder.waiting_for_other_side(owner)
  end

  test "one that fits a pair the owner said no to isn't waiting, even once the other has a category" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    # The same words leave, but it only happens to cost the same as something else.
    joint = add_account("Joint", opened_on: Date.new(2026, 1, 1))
    send_money(FRIDAY + 7, arrives: nil)
    send_money(FRIDAY + 28, arrives: nil)
    fetch
    payment = BankPayment.new(bank_payment("500.00", "From Sam", on: FRIDAY + 8), "DKK")
    income = add_movement("income", "500", account: joint, description: "From Sam", date: FRIDAY + 8)
    joint.bank_transactions.create!(movement: income, date: payment.date, minor_units: 500_00, details: payment.details)
    assert_equal [FRIDAY + 28, FRIDAY + 7], finder.one_sided.map(&:date)

    rule_for(finder.suggestions.sole, accepted: false)
    assert_equal [FRIDAY + 28], finder.one_sided.map(&:date)
    assert_equal 1, TransferFinder.waiting_for_other_side(owner).size

    salary = owner.accounts.categories.find_by!(name: "Salary")
    assert income.record(description: "From Sam", date: income.date, from: salary, to: joint, amount: payment.money)
    assert_equal [FRIDAY + 28], finder.one_sided.map(&:date)
  end

  test "numbers in the words don't matter" do
    send_money(FRIDAY, words: "Pocket money 0603")
    send_money(FRIDAY + 7, words: "Pocket money 1303")
    fetch

    assert_equal ["pocket money", 2], finder.suggestions.sole.then { |suggestion| [suggestion.key[2], suggestion.pairs.size] }
  end

  test "a payment that happens to be the same doesn't take a regular one's place" do
    2.times { |week| send_money(FRIDAY + week.weeks) }
    @payments["wages"] << bank_payment("-500.00", "Sam", on: FRIDAY + 3)
    fetch

    assert_equal [["to lunch", 2]], finder.suggestions.map { |suggestion| [suggestion.key[2], suggestion.pairs.size] }
  end

  test "leaves alone shops, other amounts, and anything the owner has sorted or changed" do
    @payments["wages"] << bank_payment("-500.00", "Example Shop", on: FRIDAY, merchant_category_code: "5411")
    @payments["lunch"] << bank_payment("500.00", "From Wages", on: FRIDAY)
    fetch
    assert_empty finder.suggestions

    owner.movements.find_by!(description: "From Wages").destroy!
    send_money(FRIDAY + 14, amount: "70.00")
    fetch
    sent = owner.movements.find_by!(description: "To Lunch")
    category = owner.accounts.categories.find_by!(name: "Presents")
    sent.record(description: "To Lunch", date: sent.date, from: @wages, to: category, amount: Money.new(minor_units: 70_00, currency: "DKK"))
    assert_empty finder.suggestions
  end

  test "a payment sorted since the page was loaded isn't joined" do
    send_money(FRIDAY)
    fetch
    sent, arrival = %w[spending income].map { |kind| owner.movements.find_by!(kind:) }
    rule = rule_for(finder.suggestions.sole)
    category = owner.accounts.categories.find_by!(name: "Presents")
    Movement.find(sent.id).record(description: "x", date: sent.date, from: @wages, to: category, amount: Money.new(minor_units: 500_00, currency: "DKK"))

    assert_not sent.join(arrival, rule:)
    assert_equal 2, owner.movements.by_hand.count
  end

  test "saying no is remembered" do
    send_money(FRIDAY)
    fetch
    rule = rule_for(finder.suggestions.sole, accepted: false)
    assert_equal 0, finder.join
    assert_empty finder.suggestions
    assert_empty finder.one_sided

    assert rule.undo
    assert_equal 1, finder.suggestions.size
  end

  test "undoing puts everything back as it was" do
    2.times { |week| send_money(FRIDAY + week.weeks) }
    fetch
    before = snapshot
    accept(finder.suggestions.sole)
    assert_not_equal before, snapshot

    assert owner.transfer_rules.sole.undo
    assert_equal before, snapshot
    assert_empty owner.transfer_rules
    assert_ledger_balances
    fetch
    assert_equal before, snapshot
  end

  test "one that isn't a transfer stays apart" do
    2.times { |week| send_money(FRIDAY + week.weeks) }
    fetch
    accept(finder.suggestions.sole)
    assert owner.movements.by_hand.first.split(keep_apart: true)
    fetch

    assert_equal %w[income spending transfer], owner.movements.by_hand.map(&:kind).sort
    assert_empty finder.one_sided
    assert_ledger_balances
  end

  test "the owner's own words are kept" do
    send_money(FRIDAY)
    fetch
    owner.movements.find_by!(kind: "income").update!(description: "Pocket money")
    accept(finder.suggestions.sole)

    assert_equal "Pocket money", owner.movements.by_hand.sole.description
  end

  test "a closed account's transfers can't be undone, and nothing else changes" do
    2.times { |week| send_money(FRIDAY + week.weeks) }
    @payments["lunch"] << bank_payment("-1000.00", "Sam", on: FRIDAY + 20)
    fetch
    accept(finder.suggestions.sole)
    assert @lunch.close
    before = snapshot
    rule = owner.transfer_rules.sole

    assert_not rule.undo
    assert_match(/Lunch is closed/, rule.errors[:base].first)
    assert_equal before, snapshot
  end

  test "deleting an account forgets its rules, and keeps the other's balance" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    @lunch.remove(even_if_used: true)

    assert_empty owner.transfer_rules.reload
    assert_equal ["spending", "Transfer to Lunch", nil], owner.movements.by_hand.sole.then { |movement| [movement.kind, movement.description, movement.transfer_rule_id] }
    assert_equal "-500.00kr", @wages.balance.to_s
  end

  test "a transfer that left before the other account started has the day it started" do
    send_money(FRIDAY)
    @lunch.change(opened_on: FRIDAY + 2)
    fetch
    before = snapshot
    accept(finder.suggestions.sole)
    assert_equal FRIDAY + 2, owner.movements.by_hand.sole.date

    owner.transfer_rules.sole.undo
    assert_equal before, snapshot
  end

  test "the bank's closing balance only counts a transfer once it has arrived" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    @lunch.bank_account.update!(balance_minor_units: 0, balance_on: FRIDAY + 1)
    @wages.bank_account.update!(balance_minor_units: -500_00, balance_on: FRIDAY + 1)

    assert_predicate @lunch.bank_account.difference, :zero?
    assert_predicate @wages.bank_account.difference, :zero?
  end

  test "saying yes joins what was shown, and leaves a more regular transfer its other end" do
    3.times { |week| send_money(FRIDAY + week.weeks) }
    @payments["wages"].push(bank_payment("-500.00", "Sam", on: FRIDAY + 3), bank_payment("-500.00", "Sam", on: FRIDAY + 24))
    @payments["lunch"] << bank_payment("500.00", "From Wages", on: FRIDAY + 24)
    fetch
    suggestion = finder.suggestions.find { |some| some.key[2] == "sam" }
    assert_equal [FRIDAY + 24], suggestion.pairs.map { |pair| pair.leaving.date }

    assert_equal 1, accept(suggestion)
    assert_equal FRIDAY + 24, owner.movements.find_by!(kind: "transfer").date
    assert_equal ["to lunch", 3], finder.suggestions.sole.then { |some| [some.key[2], some.pairs.size] }
  end

  test "a regular transfer still chooses first once its earlier ones are joined" do
    3.times { |week| send_money(FRIDAY + week.weeks) }
    fetch
    accept(finder.suggestions.sole)
    send_money(FRIDAY + 21)
    @payments["wages"] << bank_payment("-500.00", "Sam", on: FRIDAY + 24)
    fetch

    assert_equal [FRIDAY, FRIDAY + 7, FRIDAY + 14, FRIDAY + 21], owner.movements.where(kind: "transfer").order(:date).map(&:date)
  end

  test "undoing brings back the names and days the owner chose" do
    send_money(FRIDAY)
    fetch
    owner.movements.find_by!(kind: "income").update!(description: "Pocket money", date: FRIDAY + 1)
    owner.movements.find_by!(kind: "spending").update!(description: "For lunch", date: FRIDAY - 1)
    before = snapshot
    accept(finder.suggestions.sole)
    owner.transfer_rules.sole.undo

    assert_equal before, snapshot
  end

  test "one whose account or amount the owner changes is theirs, but a new name doesn't matter" do
    2.times { |week| send_money(FRIDAY + week.weeks) }
    fetch
    accept(finder.suggestions.sole)
    first, second = owner.movements.by_hand.order(:date).to_a
    amount = Money.new(minor_units: 500_00, currency: "DKK")
    assert first.record(description: "Savings", date: first.date, from: @wages, to: add_account("Savings"), amount:)
    assert second.record(description: "Renamed", date: second.date, from: @wages, to: @lunch, amount:)
    assert_equal [false, true], [first.reload.joined?, second.reload.joined?]

    assert_not first.split
    assert owner.transfer_rules.sole.undo
    assert_equal "transfer", first.reload.kind
    assert_ledger_balances
  end

  test "a fetch that started before the owner changed their mind doesn't join anything" do
    send_money(FRIDAY)
    fetch
    rule = rule_for(finder.suggestions.sole)
    late = finder
    late.one_sided
    late.send(:chosen)
    assert finder.join == 1
    assert owner.movements.by_hand.sole.split(keep_apart: true)
    assert_equal 0, late.join

    send_money(FRIDAY + 7)
    without_joining { fetch }
    late = finder
    late.send(:chosen)
    rule.reload.undo
    assert_equal 0, late.join
    assert_equal 4, owner.movements.by_hand.count
  end

  test "one that's kept apart can be joined to its real other end" do
    @payments["wages"] << bank_payment("-500.00", "To Lunch", on: FRIDAY + 3)
    @payments["lunch"] << bank_payment("500.00", "From Wages", on: FRIDAY + 3)
    fetch
    accept(finder.suggestions.sole)
    owner.movements.by_hand.sole.split(keep_apart: true)
    assert_empty finder.suggestions

    @payments["wages"] << bank_payment("-500.00", "To Lunch", on: FRIDAY)
    fetch
    assert_equal FRIDAY, owner.movements.find_by!(kind: "transfer").date
    assert_equal 1, owner.movements.where(kind: "spending").count
  end

  test "a joined transfer has both notes, and each payment gets its own back" do
    send_money(FRIDAY)
    fetch
    rule = rule_for(finder.suggestions.sole)
    join = -> {
      sent, arrival = %w[spending income].map { |kind| owner.movements.find_by!(kind:) }
      assert sent.join(arrival, rule:)
      sent
    }
    notes = -> { %w[spending income].map { |kind| owner.movements.find_by!(kind:).note } }
    owner.movements.find_by!(kind: "spending").update!(note: "For lunch")
    owner.movements.find_by!(kind: "income").update!(note: "From my wages")

    transfer = join.call
    assert_equal "For lunch\nFrom my wages", transfer.reload.note
    assert transfer.split
    assert_equal ["For lunch", "From my wages"], notes.call

    transfer = join.call
    transfer.update!(note: "For both")
    assert transfer.split
    assert_equal ["For both", nil], notes.call
    assert_empty BankTransaction.where.not(note_before: nil)
  end

  test "a problem with joining isn't a problem with the fetch" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    send_money(FRIDAY + 7)
    with_join(-> { raise "secret" }) { fetch }
    assert_nil @lunch.bank_account.reload.problem
    assert_equal 3, owner.movements.by_hand.count
  end

  test "dates and references aren't part of a kind" do
    {
      "To Lunch 6 March" => "to lunch", "To Lunch 13 April" => "to lunch", "Til frokost 3. maj 2026" => "til frokost",
      "To Lunch 6mar" => "to lunch", "To Lunch 6. mar. 2026" => "to lunch", "Ref A1B2C3" => "ref", "Ref 9F33KD-1" => "ref",
      "To Jan" => "to jan", "Marts Bageri" => "bageri", "Maya" => "maya", "6 March" => "6 march", "2026" => "2026"
    }.each do |words, kind|
      assert_equal kind, BankPayment.new(bank_payment("-1.00", words), "DKK").kind_of_words, words
    end
  end

  test "transfers that lost their rule get it back, apart from ones that never had it" do
    send_money(FRIDAY)
    fetch
    accept(finder.suggestions.sole)
    joined = owner.movements.find_by!(kind: "transfer")
    by_hand = add_movement("transfer", "50", account: @wages, to_account_id: @lunch.id)
    changed = add_movement("transfer", "70", account: @wages, to_account_id: @lunch.id)
    joined.bank_transactions.each { |row| changed.bank_transactions.create!(row.attributes.except("id", "movement_id")) }
    Movement.update_all(transfer_rule_id: nil)

    require Rails.root.join("db/migrate/20270101230000_give_transfers_their_rules_back")
    2.times { ActiveRecord::Migration.suppress_messages { GiveTransfersTheirRulesBack.new.up } }
    assert_equal [TransferRule.sole, nil, nil], [joined, by_hand, changed].map { it.reload.transfer_rule }
    assert joined.split
    assert_ledger_balances
  end

  private

  def without_joining(&) = with_join(-> { 0 }, &)

  def with_join(replacement)
    original = TransferFinder.instance_method(:join)
    TransferFinder.define_method(:join) { replacement.call }
    yield
  ensure
    TransferFinder.define_method(:join, original)
  end

  def send_money(friday, arrives: friday + 3, amount: "500.00", words: "To Lunch")
    @payments["wages"] << bank_payment("-#{amount}", words, on: friday)
    @payments["lunch"] << bank_payment(amount, "From Wages", on: arrives) if arrives
  end

  # Everything from the start each time, as these payments are months old.
  def fetch
    [@wages, @lunch].each do |account|
      account.bank_account.reload.update!(last_fetched_at: nil)
      BankFetch.new(account.bank_account, source: @bank).call
    end
  end

  def finder = TransferFinder.new(User.find(owner.id))

  def rule_for(suggestion, accepted: true)
    names = %i[from_account_id to_account_id leaving_words arriving_words]
    owner.transfer_rules.create!(accepted:, **names.zip(suggestion.key).to_h)
  end

  def accept(suggestion)
    rule_for(suggestion)
    finder.join
  end

  def snapshot
    owner.movements.reload.map { |movement| [movement.kind, movement.date, movement.description, movement.entries.map { |entry| [entry.account_id, entry.minor_units] }.sort, movement.bank_transactions.map(&:id).sort] }.sort
  end
end
