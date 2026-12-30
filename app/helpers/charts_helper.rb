module ChartsHelper
  # A mark on the axis up the side: how far down it is, as a percentage, and what to call it.
  Tick = Data.define(:down, :words, :zero)

  # For a Sparkline or a ColumnChart. Amounts leave out ".00" to save room.
  def chart_ticks(chart, currency)
    chart.ticks.map do |number|
      words = Money.new(minor_units: number, currency:).to_s.sub(/\.00(?!\d)/, "")
      Tick.new(down: chart.down(number), words:, zero: number.zero?)
    end
  end

  # Its colour is in look.css. Without one, it's grey.
  def chart_colour(number) = number ? "chart-colour-#{number}" : "chart-colour-rest"

  def share_words(share, short: false)
    return "#{(share * 100).round}%" if share >= 0.01

    short ? "<1%" : "less than 1%"
  end

  def month_words(month) = "#{month.start.strftime("%B %Y")}#{" so far" if month.current?}"

  # "Jan", or only "J" under a narrow column.
  def short_month(month)
    name = month.start.strftime("%b")
    safe_join([name.first, tag.span(name[1..], class: "columns__rest")])
  end

  # What went to each category in one currency, which come with the biggest first.
  def spending_doughnut(rows, month)
    parts = rows.map { |category, money| Doughnut::Part.new(name: category_name(category), money:, href: category_path(category, month:)) }
    Doughnut.ranked(parts, rest: "Everything else")
  end
end
