module ChartsHelper
  # Its colour is in charts.css. Without one, it's grey.
  def chart_colour(number) = number ? "chart-colour-#{number}" : "chart-colour-rest"

  def share_words(share) = (share < 0.01) ? "less than 1%" : "#{(share * 100).round}%"

  def month_words(month) = "#{month.start.strftime("%B %Y")}#{" so far" if month.current?}"

  # What went to each category in one currency, which come with the biggest first.
  def spending_doughnut(rows, month)
    parts = rows.map { |category, money| Doughnut::Part.new(name: category_name(category), money:, href: category_path(category, month:)) }
    Doughnut.ranked(parts, rest: "Everything else")
  end
end
