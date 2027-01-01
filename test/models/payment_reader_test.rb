require "test_helper"

class PaymentReaderTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup do
    @account = add_account(starting_balance: "1000")
    @savings = add_account("Rainy day", kind: "savings")
  end

  test "says the same as the payments themselves, in the order it's given" do
    bank = ExampleBank.new
    connect_bank(bank).bank_accounts.sole.use_account(@account.id)
    bank.payments += [bank_payment("-20", "Example Shop"), bank_payment("35", "Example Work")]
    BankFetch.new(@account.reload.bank_account, source: bank).call
    add_movement("spending", "5", account: @account, description: "Cash")

    rows = PaymentReader.read(owner, owner.movements.newest_first)
    movements = owner.movements.where(kind: %w[spending income]).newest_first.to_a
    assert_equal 3, rows.size
    assert_equal movements.map { |movement| [movement.id, movement.kind, movement.date, movement.description, movement.category, movement.money_entries.sole.money] },
      rows.map { |row| [row.movement_id, row.kind, row.date, row.description, row.category, row.money] }
    assert_equal movements.map { |movement| movement.bank_transactions.first&.payment&.words }, rows.map { |row| row.bank_payment&.words }
    assert_equal [@account], rows.map(&:account).uniq
  end

  test "asks the database as many times, however many payments there are" do
    add_movement("spending", "5", account: @account)
    few = count_queries { PaymentReader.read(owner, owner.movements) }
    5.times { add_movement("spending", "5", account: @account) }
    assert_equal few, count_queries { PaymentReader.read(owner, owner.movements) }
  end

  private

  def count_queries(&)
    count = 0
    ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, "sql.active_record", &)
    count
  end
end
