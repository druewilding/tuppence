require "test_helper"

class NatwestFileTest < ActiveSupport::TestCase
  include NatwestHelpers

  DAY = Date.new(2026, 3, 5)

  test "reads who, when and how much" do
    file = NatwestFile.new(natwest_file(
      [DAY, "BAC", "EXAMPLE LTD , SALARY , FP 05/03/26", "1500.00"],
      [DAY, "POS", "1234 04MAR26 C , IMAGINARY TEA 0042 , LEEDS GB", "-3.50"],
      [DAY + 1, "D/D", "PRETEND POWER", "-45"],
      [DAY + 2, "C/L", "1234 07MAR26 , CORNER BANK , HIGH ST", "-20.00"]
    ))
    payments = file.payments.map { |details| BankPayment.new(details, "GBP") }

    assert_equal ["EXAMPLE LTD", "IMAGINARY TEA 0042", "PRETEND POWER", "CORNER BANK"], payments.map(&:description)
    assert_equal ["1,500.00 GBP", "-3.50 GBP", "-45.00 GBP", "-20.00 GBP"], payments.map { |payment| payment.money.to_s }
    assert_equal [DAY, DAY, DAY + 1, DAY + 2], payments.map(&:date)
    assert payments.all? { |payment| payment.settled? && payment.readable? }
    assert_equal "cash", ShopType.for_code(payments.last.shop_kind).key
    assert_equal "'1234 04MAR26 C , IMAGINARY TEA 0042 , LEEDS GB".delete("'"), file.payments.second.dig("natwest", "description")
    assert_equal ["100.00 GBP", "1,531.50 GBP"], [file.opening.to_s, file.closing.to_s]
    assert_equal "00000012345678", file.account_number
    assert_empty file.gaps
  end

  test "keeps the account's own number and name out of the payments" do
    file = NatwestFile.new(natwest_file([DAY, "DPC", "SOMEONE", "-1.00"]))
    assert_no_match(/12345678|EXAMPLE A/, file.payments.to_json)
  end

  test "shortens account numbers, wherever they are" do
    {"To A/C 12345678" => "To A/C ending 5678", "TO A/C12345678 , RENT" => "TO A/C ending 5678", "FROM 00-00-00 12345678" => "FROM ending 5678",
     "12345678" => "Number ending 5678", "A PERSON , 000000 12345678" => "A PERSON", "IMAGINARY TEA 0042" => "IMAGINARY TEA 0042",
     "TO GB00EXMP00000012345678" => "TO ending 5678"}.each do |text, name|
      details = NatwestFile.new(natwest_file([DAY, "DPC", text, "-1.00"], number: "000000-99999999")).payments.sole
      assert_equal name, BankPayment.new(details, "GBP").description, text
      assert_no_match(/12345678/, details.to_json)
    end
  end

  test "works out the order from the balances" do
    payments = [[DAY, "POS", "FIRST", "-10.00"], [DAY, "POS", "SECOND", "-20.00"], [DAY, "POS", "THIRD", "-30.00"]]
    [true, false].each do |newest_first|
      file = NatwestFile.new(natwest_file(*payments, newest_first:))
      assert_equal %w[FIRST SECOND THIRD], file.payments.map { |payment| payment.dig("creditor", "name") }
      assert_equal "100.00 GBP", file.opening.to_s
    end
  end

  test "notices when a payment is missing" do
    contents = natwest_file([DAY, "POS", "ONE", "-10.00"], [DAY + 1, "POS", "TWO", "-20.00"], [DAY + 2, "POS", "THREE", "-30.00"])
    file = NatwestFile.new(contents.lines.reject { |line| line.include?("TWO") }.join)

    assert_equal [[DAY, DAY + 2, "-20.00 GBP"]], file.gaps.map { |gap| [gap.after, gap.before, gap.money.to_s] }
  end

  test "only calls card payments and direct debits businesses" do
    {["POS", "IMAGINARY TEA"] => true, ["D/D", "PRETEND POWER"] => true, ["DPC", "A PERSON"] => false,
     ["BAC", "A PERSON"] => false, ["DPC", "EXAMPLE LTD"] => true, ["POS", "SUMUP *A PERSON"] => false,
     ["POS", "Zettle_*A PERSON"] => false, ["POS", "IZ *A PERSON"] => false, ["POS", "PAYPAL *A PERSON"] => false, ["POS", "SQUARE PIE SHOP"] => false, ["POS", "IZAKAYA"] => true, ["POS", "WISEMAN BOOKS"] => true}.each do |(type, name), business|
      payment = BankPayment.new(NatwestFile.new(natwest_file([DAY, type, name, "-1.00"])).payments.sole, "GBP")
      assert_equal business, payment.nobody_private?, "#{type} #{name}"
    end
  end

  test "other ways of writing dates, amounts and letters" do
    ["2026-03-05", "05 Mar 2026", "5/3/2026"].each do |date|
      contents = "\uFEFFDate,Type,Description,Value,Balance,Account Name,Account Number\n#{date},POS,CAFÉ,\"-1,234.50\",\"2,000.00\",A,1\n"
      [contents, contents.delete("\uFEFF").encode("Windows-1252").b].each do |bytes|
        file = NatwestFile.new(bytes)
        assert_equal [DAY, "CAFÉ", "3,234.50 GBP"], [file.first_on, file.payments.sole.dig("creditor", "name"), file.opening.to_s]
      end
    end
  end

  test "says what's wrong with a file, but not what's in it" do
    good = natwest_file([DAY, "POS", "SECRET SHOP", "-1.00"])
    {
      "" => /doesn't look like/, "Date,Amount\n1,2" => /doesn't look like/, "\x00\xFF\x01".b => /doesn't look like/,
      NatwestHelpers::HEADER => /no payments/,
      good.sub("05/03/2026", "31/02/2026") => /date in row \d/,
      good.sub("-1.00", "lots") => /value in row \d/,
      good.sub(",99.0,", ",,") => /credit cards/,
      good.sub("'000000-12345678", "") => /which account/,
      good + "\r\n" + good.lines.last.sub("12345678", "87654321") => /more than one account/
    }.each do |contents, message|
      error = assert_raises(NatwestFile::Unreadable, message.to_s) { NatwestFile.new(contents) }
      assert_match message, error.message
      assert_no_match(/SECRET|lots/, error.message)
    end
  end
end
