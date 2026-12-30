require "test_helper"

class FileImportTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers
  include NatwestHelpers

  LAST_YEAR = [[Date.new(2025, 3, 1), "BAC", "EXAMPLE LTD", "500.00"], [Date.new(2025, 12, 31), "POS", "IMAGINARY TEA", "-20.00"]].freeze
  THIS_YEAR = [[Date.new(2026, 1, 2), "D/D", "PRETEND POWER", "-45.00"], [Date.new(2026, 2, 2), "D/D", "PRETEND POWER", "-45.00"]].freeze

  setup { travel_to Time.zone.local(2026, 6, 15, 12) }

  test "a new account starts at the first payment and ends at the bank's balance" do
    import = start_import(*LAST_YEAR)
    assert_equal 0, owner.movements.count
    account = import.open_account(name: "UK", kind: "current")

    assert_equal [Date.new(2025, 3, 1), "100.00", "580.00 GBP"], [account.reload.opened_on, account.starting_balance, account.balance.to_s]
    assert_equal 2, import.added
    assert_empty import.payments
    assert_matches_bank account
  end

  test "files can come in any order, and overlap" do
    both = LAST_YEAR + THIS_YEAR
    [[[both, "100"]], [[LAST_YEAR, "100"], [THIS_YEAR, "580"]], [[THIS_YEAR, "580"], [LAST_YEAR, "100"]], [[both.drop(1), "600"], [both.first(3), "100"]]].each_with_index do |files, index|
      number = "000000-1234567#{index}"
      account = start_import(*files.first.first, opening: files.first.last, number:).open_account(name: "UK #{index}", kind: "current")
      files.drop(1).each { |payments, opening| assert start_import(*payments, opening:, number:).use_account(nil) }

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
    again.use_account(nil)
    assert_equal 0, again.added

    more = start_import(coffee, coffee)
    assert_equal 1, more.count_new
    more.use_account(nil)
    assert_equal 2, account.movements.by_hand.count
    assert_matches_bank account
  end

  test "a deleted payment stays deleted" do
    account = start_import(*THIS_YEAR).open_account(name: "UK", kind: "current")
    account.movements.by_hand.first.destroy!
    start_import(*THIS_YEAR).use_account(nil)

    assert_equal 1, account.movements.by_hand.count
  end

  test "notices days missing between two files" do
    account = start_import(*THIS_YEAR, opening: "700").open_account(name: "UK", kind: "current")
    start_import(*LAST_YEAR).use_account(nil)

    assert_equal "610.00 GBP", account.balance.to_s
    assert_equal ["-120.00 GBP", "0.00 GBP"], account.file_imports.order(:first_on).map { |import| import.difference_before.to_s }
    assert_ledger_balances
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

  test "a file only goes where files for the same account went" do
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
    assert_not different.use_account(first.id)
    assert_not_predicate different.reload, :imported?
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
    assert_equal 0, owner.file_imports.waiting.sole.account_id.to_i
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

  private

  def assert_matches_bank(account)
    imports = account.file_imports.order(:last_on, :id).to_a
    assert imports.all? { |import| import.difference_before.zero? }
    assert_predicate imports.last.difference_after, :zero?
    assert_ledger_balances
  end
end
