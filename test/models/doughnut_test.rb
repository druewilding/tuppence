require "test_helper"

class DoughnutTest < ActiveSupport::TestCase
  test "slices go clockwise from the top, in proportion" do
    slices = Doughnut.new([part("A", 50_00), part("B", 25_00), part("C", 25_00)]).slices
    assert_equal ["100.0 16.0", "100.0 184.0", "16.0 100.0"], slices.map { |slice| slice.path[/M (\S+ \S+)/, 1] }
    assert_equal ["0 1", "0 1", "0 1"], slices.map { |slice| slice.path[/A 84 84 0 (\d \d)/, 1] }
    assert_equal "1 1", Doughnut.new([part("A", 75_00), part("B", 25_00)]).slices.first.path[/A 84 84 0 (\d \d)/, 1]
  end

  test "one part goes all the way round, and nothing isn't a part" do
    doughnut = Doughnut.new([part("A", 5), part("B", 0), part("C", -10)])
    assert_equal ["A"], doughnut.parts.map(&:name)
    assert_equal 2, doughnut.slices.sole.path.scan("A 84").size
    assert_not Doughnut.new([part("B", 0)]).any?
  end

  test "a tiny part next to a huge one can still be drawn" do
    paths = Doughnut.new([part("A", 10**12), part("B", 1)]).slices.map(&:path)
    assert(paths.all? { |path| path[/M (\S+ \S+)/, 1] != path[/(\S+ \S+)\z/, 1] })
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
