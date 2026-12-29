require "test_helper"

class ShopTypeTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  test "the tally says how many payments a rule for each type would sort, even if a shop has several types" do
    bank = ExampleBank.new
    account = add_account
    connect_bank(bank).bank_accounts.sole.use_account(account.id)
    codes = ["5541", "5541", "5541", "5411", "5411", nil, "0000"]
    bank.payments = codes.map.with_index(1) { |code, index| bank_payment("-#{index}.00", "Example Garage A/S", merchant_category_code: code) }
    bank.payments << bank_payment("5.00", "Example Garage A/S", merchant_category_code: "5541")
    BankFetch.new(account.reload.bank_account, source: bank).call

    tally = ShopType.tally(PayeeSummary.unsorted(owner))
    assert_equal [["fuel", 3], ["groceries", 2]], tally.map { |type, count| [type.key, count] }
    category = owner.accounts.categories.find_by!(name: "Transport")
    tally.each do |type, count|
      rule = owner.category_rules.new(shop_type: type.key, category:)
      assert_equal count, CategorySorter.new(owner).preview(rule).sum(&:count)
    end
  end

  test "every code is in one type, and none of them may be a person" do
    codes = ShopType::ALL.flat_map(&:codes)
    assert_equal codes.uniq, codes
    assert codes.all?(/\A\d{4}\z/)
    assert_empty codes & BankPayment::MAYBE_A_PERSON
    assert_equal ShopType::KEYS.uniq, ShopType::KEYS
    assert_equal ["eating_out", nil, nil], [ShopType.for_code("5813")&.key, ShopType.for_code("0000"), ShopType.for_code(nil)]
  end
end
