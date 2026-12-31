# What the owner has spent so far this month in one currency, day by day, beside what they've usually spent by each day of a
# month. Rent on the 1st is there in both, so it doesn't look like too much too soon.
class SpendingPace
  Day = Data.define(:date, :spent, :usual)

  # Every day of this month. What's spent is nil after today.
  attr_reader :days

  def initialize(user, currency:, today: Date.current)
    @user, @currency, @today = user, currency, today
    @months = Trends.usual_months(today, since: Trends.since(user, currency))
    @days = @months.any? ? today.all_month.map { |date| Day.new(date:, spent: (money(so_far(date)) if date <= today), usual: money(usual(date))) } : []
  end

  # There has to be something to compare it with.
  def any? = days.any? { |day| !day.usual.zero? }

  attr_reader :currency

  def now = days.find { |day| day.date == @today }

  # Whether what's spent by now isn't about the same as usual.
  def different? = (now.spent - now.usual).abs.then { |gap| gap.minor_units.positive? && gap.minor_units >= now.usual.abs.minor_units * Trends::DIFFERENT }

  def chart = @chart ||= ColumnChart.new(days.flat_map { |day| [day.spent, day.usual] }.compact.map(&:minor_units))

  # Both lines, for a box that's 100 wide and 100 high.
  def spent_line = line(days.filter_map(&:spent))

  def usual_line = line(days.map(&:usual))

  # How far across a day is, as a percentage.
  def across(place) = (100 * place.fdiv(days.size - 1)).round(2)

  private

  # Straight up on the day that something was spent, and level until the next.
  def line(amounts)
    amounts.each_with_index.map { |amount, place| "#{place.zero? ? "M" : "H"} #{across(place)} #{"#{"V " unless place.zero?}#{chart.down(amount.minor_units)}"}" }.join(" ")
  end

  # Months aren't all as long, so the last day of this one is beside the last day of each of the others.
  def usual(date)
    Trends.middle(@months.map { |start| so_far((date == date.end_of_month) ? start.end_of_month : [start + date.day - 1, start.end_of_month].min) })
  end

  # What went out from the start of a month until the end of a day in it.
  def so_far(date) = (running[date.beginning_of_month] ||= add_up(date.beginning_of_month)).fetch(date.day - 1)

  def running = @running ||= {}

  def add_up(start)
    total = 0
    start.all_month.map { |date| total += sums.fetch(date, 0) }
  end

  # What went out each day, minus refunds.
  def sums
    @sums ||= Entry.joins(:movement, :account).where(movements: {user_id: @user.id, date: @months.last..@today.end_of_month}, accounts: {kind: "spending"}, currency:)
      .group("movements.date").sum(:minor_units).transform_keys(&:to_date)
  end

  def money(minor_units) = Money.new(minor_units:, currency:)
end
