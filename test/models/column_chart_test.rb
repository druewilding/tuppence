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

  private

  def shapes(chart) = chart.columns.map { |column| [column.top, column.height] }
end
