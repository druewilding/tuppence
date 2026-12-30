# One whole shared out into parts, all in the same currency, as slices of a ring. It only works out where things go: the
# page draws it, and says every amount in words beside it.
class Doughnut
  # How many of the biggest parts get a colour when there are lots. Everything after them is grey.
  BIGGEST = 6

  # The ring sits in a square of SIZE, and these are measured along the middle of its band.
  SIZE = 200
  RADIUS = 84
  # Between slices, and the least a slice can be, as parts of the whole.
  GAP = 0.004
  THINNEST = 0.002

  # `colour` is one of those in charts.css, or nil for grey.
  Part = Data.define(:name, :money, :colour, :href) do
    def initialize(name:, money:, colour: nil, href: nil) = super
  end

  Slice = Data.define(:part, :path)

  attr_reader :parts

  # Colours the biggest parts, which come first, and puts the rest together as one. The colours go by size, so they aren't
  # the same every month.
  def self.ranked(parts, rest:)
    parts = parts.select { |part| part.money.positive? }
    biggest, others = parts.first(BIGGEST), parts.drop(BIGGEST)
    coloured = biggest.map.with_index(1) { |part, colour| part.with(colour:) }
    return new([*coloured, *others]) unless others.many?

    new([*coloured, Part.new(name: rest, money: others.map(&:money).reduce(:+))])
  end

  # Only what's more than nothing can be a slice.
  def initialize(parts)
    @parts = parts.select { |part| part.money.positive? }
  end

  def any? = parts.any?

  def total = parts.map(&:money).reduce(:+)

  # How much of the whole this is, from 0 to 1. It's only for drawing and percentages, never for sums.
  def share(money) = money.minor_units.fdiv(total.minor_units).clamp(0.0, 1.0)

  def slices
    from = 0.0
    parts.map do |part|
      size = share(part.money)
      from += size
      Slice.new(part:, path: parts.one? ? circle : arc(from - size, size))
    end
  end

  private

  def arc(from, size)
    long = [size - GAP, THINNEST].max
    "M #{point(from)} A #{RADIUS} #{RADIUS} 0 #{(long > 0.5) ? 1 : 0} 1 #{point(from + long)}"
  end

  # An arc can't end where it started, so a whole ring is two halves.
  def circle = "M #{point(0)} A #{RADIUS} #{RADIUS} 0 1 1 #{point(0.5)} A #{RADIUS} #{RADIUS} 0 1 1 #{point(0)}"

  # Clockwise from the top.
  def point(turn)
    angle = turn * 2 * Math::PI
    [SIZE / 2 + RADIUS * Math.sin(angle), SIZE / 2 - RADIUS * Math.cos(angle)].map { |number| number.round(3) }.join(" ")
  end
end
