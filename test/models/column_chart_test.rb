require "test_helper"

class ColumnChartTest < ActiveSupport::TestCase
  test "columns go up from nothing, in proportion" do
    chart = ColumnChart.new([50, 100, 0])
    assert_equal 100, chart.zero
    assert_equal [[50, 50], [0, 100], [100, 0]], shapes(chart)
  end

  test "less than nothing goes down" do
    chart = ColumnChart.new([75, -25])
    assert_equal 75, chart.zero
    assert_equal [[0, 75], [75, 25]], shapes(chart)
    assert_equal [[0, 100]], shapes(ColumnChart.new([-5]))
  end

  test "a tiny amount can still be seen, and nothing at all is empty" do
    assert_equal ColumnChart::SHORTEST, ColumnChart.new([10**12, 1]).columns.last.height
    assert_equal [[100, 0], [100, 0]], shapes(ColumnChart.new([0, 0]))
  end

  test "the axis has round numbers, level with the columns" do
    chart = ColumnChart.new([4273_00, -900_00])
    assert_equal [0, 2000_00, 4000_00], chart.ticks
    assert_equal [chart.zero, 0], [chart.down(0), chart.down(4273_00)]
    assert_equal [-20, 0], AxisTicks.between(-39, 19)
    assert_equal [0, 5000, 10_000, 15_000], AxisTicks.between(-1500, 19_614)
    assert_equal [0], AxisTicks.between(0, 0)
    assert_equal [0, 1, 2], AxisTicks.between(0, 2)
    [1, 7, 99, 100, 101, 12_345, 10**15].each { |highest| assert_includes 2..6, AxisTicks.between(0, highest).size }
  end

  private

  def shapes(chart) = chart.columns.map { |column| [column.top, column.height] }
end
