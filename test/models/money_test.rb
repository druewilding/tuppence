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

  private

  def dkk(minor_units) = Money.new(minor_units:, currency: "DKK")
end
