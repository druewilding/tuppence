# Numbers as columns side by side, up from nothing or down from it. It only works out where things go: the page draws each
# column in a box HEIGHT high, and says every amount in words.
class ColumnChart
  HEIGHT = 100
  # So that a tiny amount next to a huge one can still be seen.
  SHORTEST = 1.5

  Column = Data.define(:top, :height)

  def initialize(numbers)
    @numbers = numbers
    @lowest, @highest = [0, *numbers].minmax
  end

  # How far down nothing is.
  def zero = HEIGHT * down(0) / 100

  def ticks = AxisTicks.between(@lowest, @highest)

  # How far down a number is, as a percentage.
  def down(number) = (@highest == @lowest) ? 100 : (100 * (@highest - number).fdiv(@highest - @lowest)).round(2)

  def columns
    @numbers.map do |number|
      next Column.new(top: zero, height: 0) if number.zero?

      height = [HEIGHT * number.abs.fdiv(@highest - @lowest), SHORTEST].max.round(2)
      Column.new(top: number.positive? ? (zero - height).round(2) : zero, height:)
    end
  end
end
