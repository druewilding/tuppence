module TrendsHelper
  # What to ask an AI app, which can look into the payments behind a change.
  ASKS = ["Why did I spend more last month?", "Which of my bills have gone up?", "Any surprises this month?", "What have I spent the most on since summer?"].freeze
  # How many categories to show before the rest are folded away.
  FEW = 9

  # Without øre or pennies, as it's only to compare with. Small amounts keep them.
  def about(money)
    one = 10**Money::DECIMAL_PLACES.fetch(money.currency)
    return money.to_s if money.abs.minor_units < 10 * one

    money.with(minor_units: money.minor_units.fdiv(one).round * one).to_s.sub(/\.0+(?!\d)/, "")
  end

  # Such as "about €62 more than the usual €350".
  def change_words(change)
    return "usually nothing" if change.usual.zero?
    return "the same as usual" if change.difference.zero?

    "about #{about(change.difference.abs)} #{change.more? ? "more" : "less"} than the usual #{about(change.usual)}"
  end

  # What may explain it: the biggest payment, and the same month a year before.
  def change_details(change, month)
    [("Biggest: #{change.biggest.movement.description}, #{change.biggest.money}" if change.biggest),
      ("#{about(change.last_year)} in #{(month << 12).strftime("%B %Y")}" if change.last_year&.positive?)].compact
  end

  def pace_words(pace)
    now = pace.now
    difference = now.spent - now.usual
    compared = if difference.abs.minor_units <= now.usual.abs.minor_units * 0.05
      "about what's usual"
    else
      "about #{about(difference.abs)} #{difference.positive? ? "more" : "less"} than usual"
    end
    spent = now.spent.zero? ? "You haven't spent anything yet" : "You've spent #{about(now.spent)} by now"
    "#{spent}, which is #{compared} by the #{now.date.day.ordinalize}."
  end

  # What the chart says about a day. What's spent is only known until today.
  def pace_day_words(day) = [(about(day.spent) if day.spent), "usually #{about(day.usual)}"].compact.join(", ")

  # Such as "Was €19.00, went up to €21.00 on Thu 8 Oct 2026. That's €24.00 more per year", or if it's only been paid
  # once so far, "Usually €19.00, but €21.00 on Thu 8 Oct 2026. If it stays like that, it's €24.00 more per year".
  def price_words(change)
    per_year = "#{change.extra_per_year.abs} #{change.more? ? "more" : "less"} per year"
    return "Usually #{change.before}, but #{change.now} on #{change.since.to_fs(:day)}. If it stays like that, it's #{per_year}" unless change.sure?

    "Was #{change.before}, went #{change.more? ? "up" : "down"} to #{change.now} on #{change.since.to_fs(:day)}. That's #{per_year}"
  end

  # How wide a bar for each amount is, from 0 to 1, when they're all on one scale.
  def change_scale(changes) = [1, *changes.flat_map { |change| [change.money, change.usual] }.map(&:minor_units)].max
end
