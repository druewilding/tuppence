# A small curved line through some numbers, evenly spaced, from the lowest at the bottom to the highest at the top. It only
# works out where things go: the page stretches it to fit, and says what matters in words.
class Sparkline
  WIDTH = 100
  HEIGHT = 30
  # Above and below, so that the line isn't cut off.
  SPACE = 3

  def initialize(numbers)
    raise ArgumentError, "A line needs two numbers" unless numbers.many?

    @lowest, @highest = numbers.minmax
    @heights = numbers.map { |number| height(number) }
  end

  # How far apart the numbers are.
  def step = WIDTH.fdiv(@heights.size - 1)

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

  # How high up nothing is, if the line crosses it.
  def zero = (height(0).round(2) if @lowest.negative? && @highest.positive?)

  private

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
