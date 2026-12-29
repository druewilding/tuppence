require "test_helper"

class MoneyTest < ActiveSupport::TestCase
  test "adds and subtracts one currency" do
    assert_equal dkk(15_50), dkk(10_25) + dkk(5_25)
    assert_equal dkk(-5_00), dkk(5_00) - dkk(10_00)
  end

  test "never combines two currencies" do
    pounds = Money.new(minor_units: 1_00, currency: "GBP")

    assert_raises(ArgumentError) { dkk(1_00) + pounds }
    assert_raises(ArgumentError) { dkk(1_00) - pounds }
  end

  test "only takes whole minor units and currencies it knows" do
    assert_raises(ArgumentError) { dkk(1.5) }
    assert_raises(ArgumentError) { Money.new(minor_units: 1, currency: "dkk") }
  end

  test "is easy to read" do
    assert_equal "1,234,567.89 DKK", dkk(1_234_567_89).to_s
    assert_equal "0.05 DKK", dkk(5).to_s
    assert_equal "-0.50 DKK", dkk(-50).to_s
  end

  test "currencies without decimals" do
    assert_equal "1,500 JPY", Money.new(minor_units: 1500, currency: "JPY").to_s
    assert_equal 1500, Money.parse("1,500", "JPY").minor_units
    assert_nil Money.parse("1500.50", "JPY")
  end

  test "reads amounts in English and Danish style" do
    {
      "45" => 45_00, "45.5" => 45_50, "45,50" => 45_50, "0.05" => 5, "1234.50" => 1234_50,
      "1,234.50" => 1234_50, "1.234,50" => 1234_50, "1 234,50" => 1234_50, "1\u00a0234,50" => 1234_50, "1'234.50" => 1234_50,
      "1.234" => 1234_00, "1,234" => 1234_00, "1.234.567,8" => 1_234_567_80, " 12 " => 12_00, "-250.00" => -250_00, "−3" => -3_00
    }.each { |text, minor_units| assert_equal dkk(minor_units), Money.parse(text, "DKK"), text }
  end

  test "doesn't guess at anything that isn't clearly an amount" do
    ["", nil, "coffee", "45 kr", "1.2345", "0.500", "1234.567", "1,234,56", "1.234.56", "1,23,456", "1,234.567", "12.", ".5", "--5", "1e5", "5\n6x", "9" * 14].each do |text|
      assert_nil Money.parse(text, "DKK"), text.inspect
    end
  end

  test "what it writes for a form, it can read back" do
    [0, 5, -50, 1_234_567_89].each { |minor_units| assert_equal dkk(minor_units), Money.parse(dkk(minor_units).to_plain_s, "DKK") }
  end

  private

  def dkk(minor_units) = Money.new(minor_units:, currency: "DKK")
end
