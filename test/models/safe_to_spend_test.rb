require "test_helper"

class SafeToSpendTest < ActiveSupport::TestCase
  test "is what's left after bills and money set aside" do
    assert_equal dkk(65_00), SafeToSpend.new(balance: dkk(100_00), upcoming_bills: dkk(25_00), set_aside: dkk(10_00)).amount
  end

  test "goes below zero when there isn't enough" do
    assert_equal dkk(-5_00), SafeToSpend.new(balance: dkk(20_00), upcoming_bills: dkk(25_00), set_aside: dkk(0)).amount
  end

  test "keeps each currency in the demo apart" do
    assert_equal ["5,249.50 DKK", "247.31 GBP"], SafeToSpend.demo.map { |safe| safe.amount.to_s }
  end

  private

  def dkk(minor_units) = Money.new(minor_units:, currency: "DKK")
end
