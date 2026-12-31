# The one thing from the Trends page that's most worth a look today, for the home page. A bill with a new price comes first,
# while it's news. Then it's how this month is going, once there's enough of it to say, or else what changed most last month.
class TrendHighlight
  # How many days a new price is news for, from when it was sure to be one.
  NEWS = 14
  # The day of the month from which this month so far says something.
  ENOUGH_OF_MONTH = 10

  # `kind` is price, pace or change, and `about` is a PriceChange, a SpendingPace or a Trends::Change. `month` is the one it's
  # about, for a change.
  attr_reader :kind, :about, :currency, :month

  # Nil if nothing's different, or it's too early to say. If two currencies have the same kind, the busiest one wins.
  def self.find(user, today: Date.current)
    currencies = Trends.currencies(user)
    [:price, :pace, :change].each do |kind|
      currencies.each { |currency| send(kind, user, currency, today)&.then { |found| return found } }
    end
    nil
  end

  def self.price(user, currency, today)
    news = PriceChange.all(user, currency:, today:).select { |change| change.sure_since > today - NEWS }
    news.max_by { |change| change.extra_per_year.abs.minor_units }&.then { |change| new(:price, change, currency) }
  end

  def self.pace(user, currency, today)
    return if today.day < ENOUGH_OF_MONTH

    pace = SpendingPace.new(user, currency:, today:)
    new(:pace, pace, currency) if pace.any? && pace.different?
  end

  # What isn't sorted yet says nothing about where the money went.
  def self.change(user, currency, _today)
    trends = Trends.new(user, currency:)
    change = (trends.more + trends.less).reject { |some| some.category.uncategorised? }.max_by { |some| some.difference.abs.minor_units }
    new(:change, change, currency, month: trends.month) if change
  end
  private_class_method :price, :pace, :change

  def initialize(kind, about, currency, month: nil)
    @kind, @about, @currency, @month = kind, about, currency, month
  end
end
