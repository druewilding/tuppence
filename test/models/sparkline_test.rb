require "test_helper"

class SparklineTest < ActiveSupport::TestCase
  test "it goes from left to right, with the highest at the top" do
    assert_equal ["0.0 27.0", "50.0 3.0", "100.0 15.0"], points([0, 100, 50])
  end

  test "the curve never goes past the numbers it's between" do
    numbers = [0, 5, 100, 101, 101, 20, 300, -40, -40, 0]
    heights = points(numbers).map { |point| point.split.last.to_f }
    curves(numbers).each_with_index do |curve, place|
      low, high = heights[place, 2].minmax
      curve.map { |point| point.split.last.to_f }.each { |height| assert_includes (low - 0.01)..(high + 0.01), height }
    end
  end

  test "a line that never changes is in the middle" do
    assert_equal ["0.0 15.0", "100.0 15.0"], points([7, 7])
    assert_nil Sparkline.new([0, 0]).zero
  end

  test "nothing is only marked if the line crosses it" do
    assert_equal 15.0, Sparkline.new([-10, 10]).zero
    assert_nil Sparkline.new([0, 10]).zero
    assert_nil Sparkline.new([-10, -5]).zero
  end

  test "it can always have nothing on it" do
    line = Sparkline.new([50, 100], from_zero: true)
    assert_equal 27.0, line.zero
    assert_equal [[0.0, 50.0], [100.0, 10.0]], line.points
    assert_equal 3.0, Sparkline.new([-50, -100], from_zero: true).zero
    assert_equal 15.0, Sparkline.new([0, 0], from_zero: true).zero
  end

  test "it's red below nothing" do
    assert_nil Sparkline.new([0, 10]).red_from
    assert_in_delta 0.5, Sparkline.new([-10, 10]).red_from, 0.02
    assert_equal 0, Sparkline.new([-10, -5]).red_from
    assert_equal 0, Sparkline.new([-10, -10]).red_from
  end

  test "it ends where the line does" do
    assert_equal "M 100.0 3.0 h 0", Sparkline.new([1, 2]).ending
  end

  private

  def curves(numbers) = Sparkline.new(numbers).path.scan(/C (\S+ \S+) (\S+ \S+) (\S+ \S+)/)

  def points(numbers) = [Sparkline.new(numbers).path[/M (\S+ \S+)/, 1], *curves(numbers).map(&:last)]
end
