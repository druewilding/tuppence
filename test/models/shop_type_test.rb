require "test_helper"

class ShopTypeTest < ActiveSupport::TestCase
  test "every code is in one type, and none of them may be a person" do
    codes = ShopType::ALL.flat_map(&:codes)
    assert_equal codes.uniq, codes
    assert codes.all?(/\A\d{4}\z/)
    assert_empty codes & BankPayment::MAYBE_A_PERSON
    assert_equal ShopType::KEYS.uniq, ShopType::KEYS
    assert_equal ["eating_out", nil, nil], [ShopType.for_code("5813")&.key, ShopType.for_code("0000"), ShopType.for_code(nil)]
  end
end
