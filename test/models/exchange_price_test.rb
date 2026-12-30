require "test_helper"

class ExchangePriceTest < ActiveSupport::TestCase
  test "it's the same price whichever way the money went" do
    assert_equal "9.00 DKK for each GBP", price([-900_00, "DKK"], [100_00, "GBP"]).to_s
    assert_equal "9.00 DKK for each GBP", price([-100_00, "GBP"], [900_00, "DKK"]).to_s
  end

  test "a range has the lowest first, and one price is only shown once" do
    prices = [price([-100_00, "GBP"], [900_00, "DKK"]), price([-100_00, "GBP"], [880_00, "DKK"])]
    assert_equal "8.80 to 9.00 DKK for each GBP", ExchangePrice.range(prices)
    assert_equal "9.00 DKK for each GBP", ExchangePrice.range([prices.first] * 2)
  end

  test "currencies worth about the same are always the same way round" do
    prices = [price([-98_00, "EUR"], [100_00, "CHF"]), price([-102_00, "EUR"], [100_00, "CHF"])]
    assert_equal ["0.98 EUR for each CHF", "1.02 EUR for each CHF"], prices.map(&:to_s)
    assert_equal "0.98 to 1.02 EUR for each CHF", ExchangePrice.range(prices)
  end

  test "currencies without pence count in whole ones" do
    assert_equal "22.00 JPY for each DKK", price([-100_00, "DKK"], [2200, "JPY"]).to_s
  end

  test "it rules out amounts that can't be the same money" do
    assert_predicate price([-900_00, "DKK"], [100_00, "GBP"]), :possible?
    assert_predicate price([-100_00, "GBP"], [820_00, "DKK"]), :possible?
    assert_not_predicate price([-100_00, "DKK"], [100_00, "GBP"]), :possible?
    assert_not_predicate price([-500_00, "GBP"], [30_000_00, "DKK"]), :possible?
  end

  test "fees make prices vary a little" do
    usual = price([-900_00, "DKK"], [100_00, "GBP"])
    assert price([-940_00, "DKK"], [100_00, "GBP"]).similar?(usual)
    assert_not price([-1100_00, "DKK"], [100_00, "GBP"]).similar?(usual)
    assert_not price([-700_00, "DKK"], [100_00, "GBP"]).similar?(usual)
  end

  test "there's a rough worth for every currency" do
    assert_equal Money::DECIMAL_PLACES.keys.sort, ExchangePrice::ROUGH_WORTH.keys.sort
  end

  private

  def price(leaving, arriving) = ExchangePrice.new(*[leaving, arriving].map { |minor_units, currency| Money.new(minor_units:, currency:) })
end
