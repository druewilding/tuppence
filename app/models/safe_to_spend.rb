# What's left to spend in one currency, once upcoming bills and money set aside are taken care of.
class SafeToSpend
  attr_reader :balance, :upcoming_bills, :set_aside

  # Made-up money, until Tuppence has a ledger to work from.
  def self.demo
    [
      new(
        balance: Money.new(minor_units: 18_450_00, currency: "DKK"),
        upcoming_bills: Money.new(minor_units: 9_200_00, currency: "DKK"),
        set_aside: Money.new(minor_units: 4_000_50, currency: "DKK")
      ),
      new(
        balance: Money.new(minor_units: 412_30, currency: "GBP"),
        upcoming_bills: Money.new(minor_units: 64_99, currency: "GBP"),
        set_aside: Money.new(minor_units: 100_00, currency: "GBP")
      )
    ]
  end

  def initialize(balance:, upcoming_bills:, set_aside:)
    @balance = balance
    @upcoming_bills = upcoming_bills
    @set_aside = set_aside
  end

  def amount = balance - upcoming_bills - set_aside
end
