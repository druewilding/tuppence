# What went to a category each month in one currency, or came from it, for a year. Refunds come off spending, so a month can
# be less than nothing.
class CategoryHistory
  MONTHS = 12

  Month = Data.define(:start, :money) do
    # It isn't over yet.
    def current? = start == Date.current.beginning_of_month
  end

  attr_reader :months

  # One for each currency with something in it. It's the latest year, unless the month being looked at is before that.
  def self.all(category, showing: Date.current)
    first = [Date.current.months_ago(MONTHS - 1), showing].min.beginning_of_month
    last = first.months_since(MONTHS - 1)
    sums = category.entries.joins(:movement).where(movements: {date: first..last.end_of_month})
      .group(:currency, Arel.sql("strftime('%Y-%m', movements.date)")).sum(:minor_units)
    opened = category.user.accounts.money.group(:currency).minimum(:opened_on)
    # Income leaves the ledger's side to reach the owner, so it's negative there.
    sign = (category.kind == "income") ? -1 : 1

    sums.keys.map(&:first).uniq.sort.map do |currency|
      # Nothing is known from before then, which isn't the same as spending nothing.
      since = [first, opened[currency]].compact.max
      months = (since.beginning_of_month..last).select { |day| day.day == 1 }.map do |start|
        Month.new(start:, money: Money.new(minor_units: sign * sums.fetch([currency, start.strftime("%Y-%m")], 0), currency:))
      end
      new(months, since:)
    end
  end

  # `since` is the first day that counts, which may be partway through the first month.
  def initialize(months, since:)
    @months = months
    @since = since
  end

  # One month has nothing to be compared with.
  def any? = months.many?

  def currency = months.first.money.currency

  # The latest, if there are several.
  def most = months.reverse.max_by { |month| month.money.minor_units }

  # Only whole months, or it would come out too low.
  def whole_months = months.reject { |month| month.current? || month.start < @since }

  # To the nearest øre or penny, or nil if there aren't enough months to say.
  def average
    return unless whole_months.many?

    sum = whole_months.map(&:money).reduce(:+)
    sum.with(minor_units: sum.minor_units.fdiv(whole_months.size).round)
  end

  def columns = chart.columns

  def zero = chart.zero

  private

  def chart = @chart ||= ColumnChart.new(months.map { |month| month.money.minor_units })
end
