require "test_helper"

class FileImportTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers
  include NatwestHelpers
  include ActiveJob::TestHelper

  LAST_YEAR = [[Date.new(2025, 3, 1), "BAC", "EXAMPLE LTD", "500.00"], [Date.new(2025, 12, 31), "POS", "IMAGINARY TEA", "-20.00"]].freeze
  THIS_YEAR = [[Date.new(2026, 1, 2), "D/D", "PRETEND POWER", "-45.00"], [Date.new(2026, 2, 2), "D/D", "PRETEND POWER", "-45.00"]].freeze

  setup do
    travel_to Time.zone.local(2026, 6, 15, 12)
    queue_adapter.perform_enqueued_jobs = true
  end

  # The adapter is shared with other tests.
  teardown { queue_adapter.perform_enqueued_jobs = false }

  test "a new account starts at the first payment and ends at the bank's balance" do
    import = start_import(*LAST_YEAR)
    assert_equal 0, owner.movements.count
    account = import.open_account(name: "UK", kind: "current")

    assert_equal [Date.new(2025, 3, 1), "100.00", "580.00 GBP"], [account.reload.opened_on, account.starting_balance, account.balance.to_s]
    assert_equal 2, import.reload.added
    assert_empty import.payments
    assert_matches_bank account
  end

  test "files can come in any order, and overlap" do
    both = LAST_YEAR + THIS_YEAR
    [[[both, "100"]], [[LAST_YEAR, "100"], [THIS_YEAR, "580"]], [[THIS_YEAR, "580"], [LAST_YEAR, "100"]], [[both.drop(1), "600"], [both.first(3), "100"]]].each_with_index do |files, index|
      number = "000000-1234567#{index}"
      account = start_import(*files.first.first, opening: files.first.last, number:).open_account(name: "UK #{index}", kind: "current")
      files.drop(1).each { |payments, opening| assert start_import(*payments, opening:, number:).use_account }

      assert_equal 4, account.movements.by_hand.count, index
      assert_equal [Date.new(2025, 3, 1), "100.00", "490.00 GBP"], [account.reload.opened_on, account.starting_balance, account.balance.to_s], index
      assert_matches_bank account
    end
  end

  test "the same file again adds nothing, and a second coffee that day does" do
    coffee = [Date.new(2026, 6, 15), "POS", "COFFEE", "-3.00"]
    account = start_import(coffee).open_account(name: "UK", kind: "current")
    again = start_import(coffee)
    assert_equal 0, again.count_new
    again.use_account
    assert_equal 0, again.reload.added

    more = start_import(coffee, coffee)
    assert_equal 1, more.count_new
    more.use_account
    assert_equal 2, account.movements.by_hand.count
    assert_matches_bank account
  end

  test "a deleted payment stays deleted" do
    account = start_import(*THIS_YEAR).open_account(name: "UK", kind: "current")
    account.movements.by_hand.first.destroy!
    start_import(*THIS_YEAR).use_account

    assert_equal 1, account.movements.by_hand.count
  end

  test "days missing between two files are noticed, until a file has them" do
    middle = [[Date.new(2025, 12, 31), "POS", "MORE TEA", "-20.00"], [Date.new(2026, 1, 1), "BAC", "A PERSON", "140.00"]]
    account = start_import(*THIS_YEAR, opening: "700").open_account(name: "UK", kind: "current")
    start_import(*LAST_YEAR).use_account

    assert_equal [[Date.new(2025, 12, 31), Date.new(2026, 1, 2)]], gaps(account)
    assert_equal "-120.00 GBP", (account.balance - Money.new(minor_units: 610_00, currency: "GBP")).to_s
    start_import(*middle, opening: "580").use_account
    assert_equal "610.00 GBP", account.balance.to_s
    assert_matches_bank account
  end

  test "a payment missing from a file is noticed, until a file has it" do
    day = Date.new(2026, 3, 5)
    [[day, day, day], [day, day + 1, day + 2]].each_with_index do |(first, second, third), index|
      payments = [[first, "POS", "ONE", "-1.00"], [second, "POS", "TWO", "-2.00"], [third, "POS", "THREE", "-3.00"]]
      contents = natwest_file(*payments, number: "1234567#{index}")
      account = FileImport.start(user: owner, contents: contents.lines.reject { |line| line.include?("TWO") }.join).open_account(name: "UK #{index}", kind: "current")
      assert_equal [[first, third]], gaps(account)
      assert_equal "-2.00 GBP", account.file_imports.sole.difference.to_s

      FileImport.start(user: owner, contents:).use_account
      assert_equal "94.00 GBP", account.balance.to_s
      assert_matches_bank account
    end
  end

  test "files that split a day between them" do
    day = Date.new(2026, 3, 5)
    morning = [[day, "POS", "SHOP A", "-3.00"], [day, "POS", "SHOP A", "-4.00"]]
    evening = [[day, "POS", "SHOP B", "-3.00"], [day, "POS", "SHOP A", "-4.00"]]
    [[[morning, "100"], [evening, "93"]], [[evening, "93"], [morning, "100"]]].each_with_index do |((first, opening), (second, then_opening)), index|
      number = "1234567#{index}"
      account = start_import(*first, opening:, number:).open_account(name: "UK #{index}", kind: "current")
      again = start_import(*second, opening: then_opening, number:)
      assert_equal 2, again.count_new
      again.use_account

      assert_equal ["100.00", "86.00 GBP"], [account.reload.starting_balance, account.balance.to_s]
      assert_empty gaps(account)
      assert_ledger_balances
    end
  end

  test "changes made by hand don't look like missing payments" do
    account = start_import(*LAST_YEAR).open_account(name: "UK", kind: "current")
    account.movements.by_hand.newest_first.first.destroy!
    start_import(*THIS_YEAR, opening: "580").use_account

    assert_empty gaps(account)
    assert_equal "-20.00 GBP", account.file_imports.order(:last_on).last.difference.to_s
  end

  test "a day that ends where it started" do
    day = Date.new(2026, 3, 5)
    account = start_import([day - 1, "POS", "TEA", "-5.00"], [day, "POS", "TEA", "-5.00"], [day, "BAC", "REFUND", "5.00"], [day + 1, "POS", "TEA", "-5.00"]).open_account(name: "UK", kind: "current")
    assert_empty gaps(account)
  end

  test "an account added by hand keeps what's in it, and payments already there are matched" do
    account = add_account("UK", currency: "GBP", opened_on: Date.new(2026, 1, 1), starting_balance: "580")
    typed = add_movement("spending", "45", account:, description: "Electricity", date: Date.new(2026, 1, 3))
    import = start_import(*LAST_YEAR, *THIS_YEAR)
    assert_equal [account], import.possible_accounts.to_a
    assert import.use_account(account.id)

    assert_equal "Electricity", typed.reload.description
    assert_equal 4, account.movements.by_hand.count
    assert_equal ["100.00", "490.00 GBP"], [account.reload.starting_balance, account.balance.to_s]
    assert_ledger_balances
  end

  test "a typed payment from just after the old start isn't counted twice" do
    account = add_account("UK", currency: "GBP", opened_on: Date.new(2026, 1, 1), starting_balance: "625")
    add_movement("spending", "45", account:, description: "Electricity", date: Date.new(2026, 1, 1))
    start_import([Date.new(2025, 12, 30), "D/D", "PRETEND POWER", "-45.00"], [Date.new(2026, 1, 5), "POS", "TEA", "-5.00"], opening: "625").use_account(account.id)

    assert_equal "575.00 GBP", account.balance.to_s
    assert_matches_bank account
  end

  test "files go by themselves where files for the same account went" do
    first = start_import(*THIS_YEAR).open_account(name: "UK", kind: "current")
    other = add_account("Another", currency: "GBP")
    add_account("Danish")

    same = start_import(*THIS_YEAR)
    assert_equal first, same.known_account
    same.use_account(other.id)
    assert_equal first, same.account

    different = start_import(*THIS_YEAR, number: "000000-99999999")
    assert_nil different.known_account
    assert_equal [other], different.possible_accounts.to_a
    assert_equal [first], different.doubtful_accounts.to_a

    # Such as after SECRET_KEY_BASE has changed.
    assert different.use_account(first.id)
    assert_equal 2, first.movements.by_hand.count
    assert_equal first, start_import(*THIS_YEAR, number: "000000-99999999").known_account
  end

  test "sending it twice adds it once" do
    import = start_import(*THIS_YEAR)
    twin = FileImport.find(import.id)
    import.open_account(name: "UK", kind: "current")
    twin.open_account(name: "UK again", kind: "current")

    assert_equal 1, owner.accounts.money.count
    assert_equal 2, owner.movements.by_hand.count
  end

  test "closed accounts and ones without a name change nothing" do
    import = start_import(*THIS_YEAR)
    assert_predicate import.open_account(name: "", kind: "current").errors[:name], :any?
    account = import.open_account(name: "UK", kind: "current")
    add_movement("spending", "10", account:, date: Date.current)
    assert_predicate account.balance, :zero?
    account.close

    assert_not start_import(*THIS_YEAR).use_account(account.id)
    assert_equal 1, owner.file_imports.waiting.count
  end

  test "rules sort the payments, including into an account I can't see" do
    wise = owner.accounts.create!(kind: "unseen", name: "Wise")
    owner.category_rules.create!(words: "imaginary wise", category: wise)
    bills = owner.accounts.categories.find_by!(name: "Bills")
    owner.category_rules.create!(words: "pretend power", category: bills)
    start_import([Date.new(2026, 1, 1), "BAC", "IMAGINARY WISE , REF 1", "1000.00"], *THIS_YEAR).open_account(name: "UK", kind: "current")

    assert_equal ["1,000.00 GBP"], wise.flows.map { |flow| flow.came.to_s }
    assert_equal 2, bills.entries.count
    assert_empty MoneyMonth.new(owner, start: Date.new(2026, 1, 1)).totals.values.reject { |total| total[:in].zero? }
  end

  test "keeps no account number, and only one file at a time" do
    start_import(*LAST_YEAR)
    import = start_import(*THIS_YEAR)

    assert_equal [import], owner.file_imports.to_a
    assert_no_match(/12345678/, import.attributes.to_json)
  end

  test "one that's interrupted carries on where it stopped" do
    import = start_import(*LAST_YEAR, *THIS_YEAR)
    calls = 0
    original = FileAdder.instance_method(:add_one)
    FileAdder.define_method(:add_one) { |*args| ((calls += 1) == 3) ? raise("SECRET SHOP") : original.bind_call(self, *args) }
    stub_at_once(1) { import.open_account(name: "UK", kind: "current") }
    FileAdder.remove_method(:add_one)

    assert_predicate import.reload, :stuck?
    assert_equal "Something went wrong at my end.", import.problem
    account = owner.accounts.money.sole
    assert_equal 2, account.movements.by_hand.count
    assert import.use_account
    assert_equal 4, account.movements.by_hand.count
    assert_nil import.reload.problem
    assert_matches_bank account
  end

  test "one file at a time, and an old try can't write" do
    account = start_import(*LAST_YEAR).open_account(name: "UK", kind: "current")
    queue_adapter.perform_enqueued_jobs = false
    import = start_import(*THIS_YEAR, opening: "580")
    assert import.use_account
    other = start_import(*THIS_YEAR, opening: "580")
    assert_not other.use_account
    assert_equal import, FileImport.find(import.id)

    stale = import.import_token
    travel FileImport::IMPORT_LIMIT + 1.second
    assert_predicate import, :stuck?
    assert import.use_account
    FileImportJob.perform_now(import.id, stale)
    assert_equal 2, account.movements.by_hand.count
    FileImportJob.perform_now(import.id, import.import_token)
    assert_equal 4, account.movements.by_hand.count
  end

  test "card payments in shops aren't transfers" do
    start_import([Date.new(2026, 3, 5), "POS", "IMAGINARY TEA", "-20.00"], [Date.new(2026, 3, 5), "DPC", "TO SAVINGS", "-30.00"], number: "1").open_account(name: "UK", kind: "current")
    start_import([Date.new(2026, 3, 6), "BAC", "A PERSON", "20.00"], [Date.new(2026, 3, 6), "BAC", "FROM CURRENT", "30.00"], number: "2").open_account(name: "UK savings", kind: "savings")

    assert_equal ["to savings"], TransferFinder.new(owner).suggestions.map { |suggestion| suggestion.key[2] }
  end

  private

  def gaps(account) = MissingPayments.new(account).gaps.map { |gap| [gap.after, gap.before] }

  def stub_at_once(size)
    before = AddsPayments::AT_ONCE
    silence_warnings { AddsPayments.const_set(:AT_ONCE, size) }
    yield
  ensure
    silence_warnings { AddsPayments.const_set(:AT_ONCE, before) }
  end

  def assert_matches_bank(account)
    assert_empty gaps(account)
    assert_predicate account.file_imports.order(:last_on, :id).last.difference, :zero?
    assert_ledger_balances
  end
end
