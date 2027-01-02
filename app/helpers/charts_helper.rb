module ChartsHelper
  # How a chart writes the amounts up its side, which are minor units. They leave out ".00" to save room.
  def chart_amounts(currency) = ->(minor_units) { Money.new(minor_units:, currency:).to_s.sub(/\.00(?!\d)/, "") }

  # A Doughnut's parts, for klods' donut and the list beside it. One without a colour is grey.
  def doughnut_items(doughnut) = doughnut.parts.map { |part| {label: part.name, value: part.money.minor_units, amount: part.money.to_s, color: part.colour || "rest", href: part.href} }

  def share_words(share, short: false)
    return "#{(share * 100).round}%" if share >= 0.01

    short ? "<1%" : "less than 1%"
  end

  def month_words(month) = "#{month.start.strftime("%B %Y")}#{" so far" if month.current?}"

  # A month in a column chart. Its year is under every January, and the first one if that isn't right before it, as they'd touch on a phone.
  def month_column(month, place, name: month_words(month), **rest) = {label: month.start.strftime("%b"), name:, note: (month.start.year if month.start.month == 1 || (place.zero? && month.start.month != 12)), **rest}

  # What went to each category in one currency, which come with the biggest first.
  def spending_doughnut(rows, month)
    parts = rows.map { |category, money| Doughnut::Part.new(name: category_name(category), money:, href: category_path(category, month:)) }
    Doughnut.ranked(parts, rest: "Everything else")
  end
end
