# A small curved line through some numbers, evenly spaced, from the lowest at the bottom to the highest at the top. It only
# works out where things go: the page stretches it to fit, and says what matters in words.
class Sparkline
  WIDTH = 100
  HEIGHT = 30
  # Above and below, so that the line isn't cut off.
  SPACE = 3

  # With `from_zero`, nothing is always on the chart, however far away the line is.
  def initialize(numbers, from_zero: false)
    raise ArgumentError, "A line needs two numbers" unless numbers.many?

    @from_zero = from_zero
    @lowest, @highest = (from_zero ? [0, *numbers] : numbers).minmax
    @heights = numbers.map { |number| height(number) }
  end

  # The curve never goes higher or lower than the numbers on either side of it, so it doesn't show money that was never
  # there. That takes a level curve wherever the line turns, and a gentle one everywhere else.
  def path
    curves = @heights.each_cons(2).with_index.map do |(from, to), place|
      "C #{point(place + 1 / 3r, from + slopes[place] / 3)} #{point(place + 2 / 3r, to - slopes[place + 1] / 3)} #{point(place + 1, to)}"
    end
    "M #{point(0, @heights.first)} #{curves.join(" ")}"
  end

  # Where it ends, as a line without a length. Round ends make it a dot, which stays round when the page stretches it.
  def ending = "M #{point(@heights.size - 1, @heights.last)} h 0"

  # Where nothing is, if it's on the chart.
  def zero = (height(0).round(2) if @from_zero || (@lowest.negative? && @highest.positive?))

  # How far down it turns red for being less than nothing, from 0 to 1, or nil if it never does. It's just past the middle
  # of the line for nothing, so that a line resting on it isn't half red.
  def red_from
    return unless @lowest.negative?

    zero ? ((zero + 0.4) / HEIGHT).round(3) : 0
  end

  def ticks = AxisTicks.between(@lowest, @highest)

  # How far down a number is, as a percentage.
  def down(number) = (100 * height(number) / HEIGHT).round(2)

  # Where each number is, across and down, as percentages.
  def points = @heights.each_with_index.map { |height, place| [(place * step).round(2), (100 * height / HEIGHT).round(2)] }

  private

  # How far apart the numbers are.
  def step = WIDTH.fdiv(@heights.size - 1)

  # Down from the top, as SVG counts. If nothing changes, it's in the middle.
  def height(number)
    return HEIGHT / 2.0 if @highest == @lowest

    SPACE + (HEIGHT - 2 * SPACE) * (@highest - number).fdiv(@highest - @lowest)
  end

  # How steep the curve is at each number.
  def slopes
    @slopes ||= begin
      changes = @heights.each_cons(2).map { |from, to| to - from }
      between = changes.each_cons(2).map { |before, after| (before * after > 0) ? 2 * before * after / (before + after) : 0.0 }
      [changes.first, *between, changes.last]
    end
  end

  def point(place, height) = "#{(place * step).to_f.round(2)} #{height.round(2)}"
end
