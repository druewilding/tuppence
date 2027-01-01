require "test_helper"

class DoughnutTest < ActiveSupport::TestCase
  test "nothing isn't a part, and shares are of what is" do
    doughnut = Doughnut.new([part("A", 75), part("B", 0), part("C", -10), part("D", 25)])
    assert_equal %w[A D], doughnut.parts.map(&:name)
    assert_equal [0.75, 0.0], [75, -10].map { |some| doughnut.share(Money.new(minor_units: some, currency: "DKK")) }
    assert_not Doughnut.new([part("B", 0)]).any?
  end

  test "the biggest have colours, and the rest are together" do
    parts = (1..8).map { |number| part("P#{number}", 100 - number) }
    doughnut = Doughnut.ranked(parts, rest: "Everything else")
    assert_equal [1, 2, 3, 4, 5, 6, nil], doughnut.parts.map(&:colour)
    assert_equal ["Everything else", 93 + 92], doughnut.parts.last.then { |rest| [rest.name, rest.money.minor_units] }
    # One left over keeps its own name.
    assert_equal "P7", Doughnut.ranked(parts.first(7), rest: "Everything else").parts.last.name
  end

  private

  def part(name, minor_units) = Doughnut::Part.new(name:, money: Money.new(minor_units:, currency: "DKK"))
end
