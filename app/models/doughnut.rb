# One whole shared out into parts, all in the same currency. klods' donut draws it, and the page says every amount in words
# beside it.
class Doughnut
  # How many of the biggest parts get a colour when there are lots. Everything after them is grey.
  BIGGEST = 6

  # `colour` is the number of one of klods' chart colours, or nil for grey.
  Part = Data.define(:name, :money, :colour, :href) do
    def initialize(name:, money:, colour: nil, href: nil) = super
  end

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
end
