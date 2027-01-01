# How the owner's money comes and goes from month to month in one currency, and what was different in one of those months.
# It only says what changed: whether that's good or bad is up to the owner.
class Trends
  # How many whole months before a month say what's usual, and how many it takes. The middle one is used, so something that's
  # only paid once a year doesn't count, however big it is.
  USUAL = 6
  ENOUGH = 3
  # How different a category has to be: this much of what's usual for it, and of what usually goes out altogether.
  DIFFERENT = 0.1
  MATTERS = 0.01

  # `usual` and `last_year`, for the same month, are nil if Tuppence doesn't know. `biggest` is the biggest payment.
  Change = Data.define(:category, :money, :usual, :last_year, :biggest) do
    def difference = money - usual

    def more? = difference.positive?
  end

  Flow = Data.define(:start, :in, :out) do
    def current? = start == Date.current.beginning_of_month

    def left = self.in - out
  end

  attr_reader :month, :currency

  # The ones the owner has spent or been paid in, with their main currency first and then the busiest.
  def self.currencies(user)
    Entry.joins(:movement, :account).where(movements: {user_id: user.id}, accounts: {kind: %w[income spending]})
      .group(:currency).count.sort_by { |currency, count| [(currency == user.main_currency) ? 0 : 1, -count, currency] }.map(&:first)
  end

  # The first day that counts, as nothing is known from before then.
  def self.since(user, currency) = user.accounts.money.where(currency:).minimum(:opened_on) || Date.current

  # The first days of the whole months before this one that say what's usual, or none if there aren't enough.
  def self.usual_months(month, since:)
    months = (1..USUAL).map { |back| month.beginning_of_month << back }.select { |start| start >= since }
    (months.size >= ENOUGH) ? months : []
  end

  # The middle amount, or halfway between the middle two.
  def self.middle(numbers)
    sorted = numbers.sort
    ((sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2])/2r).round
  end

  # `month` is any day in the one to look at. It has to be over, or it would look like less than usual.
  def initialize(user, currency:, month: nil)
    @user = user
    @currency = currency
    @month = (month || last_month).beginning_of_month.clamp(first_month, last_month)
  end

  def since = @since ||= Trends.since(@user, currency)

  def previous = ((month << 1) if month > first_month)

  def following = ((month >> 1) if month < last_month)

  # Whether there's enough to say what's usual.
  def usual? = usual_months.any?

  # What went out altogether that month, as a Change without a category.
  def altogether = Change.new(category: nil, money: spent(month), usual: usual_spent, last_year: (spent(month << 12) if last_year?), biggest: nil)

  # Every category that's different or usually isn't empty, with the biggest differences first.
  def changes
    @changes ||= usual? ? spending.filter_map { |category| change_in(category) }.sort_by { |change| [-change.difference.abs.minor_units, change.category.name] } : []
  end

  def more = changes.select { |change| different?(change) && change.more? }

  def less = changes.select { |change| different?(change) && !change.more? }

  # Money in and out for each month of the last year.
  def flows
    @flows ||= year.map { |start| Flow.new(start:, in: money(-sum_of("income", start)), out: spent(start)) }
  end

  # What came and went in a usual month, on average. Nil if there aren't enough whole months to say.
  def average_flow
    whole = flows.select { |flow| whole?(flow) }
    return unless whole.many?

    average = ->(amounts) { money((amounts.sum(&:minor_units) / whole.size.to_r).round) }
    Flow.new(start: nil, in: average.call(whole.map(&:in)), out: average.call(whole.map(&:out)))
  end

  # Whether Tuppence knows all of that month. This one isn't over, and the first may have started before the accounts did.
  def whole?(flow) = !flow.current? && flow.start >= since

  # A pair of columns for each month, first in and then out, all on one scale.
  def flow_chart = @flow_chart ||= ColumnChart.new(flows.flat_map { |flow| [flow.in, flow.out] }.map(&:minor_units))

  # Each category with something in it in the last year, as a CategoryHistory, with the biggest first.
  def histories
    return {} unless year.many?

    @histories ||= spending.index_with { |category| CategoryHistory.new(year.map { |start| CategoryHistory::Month.new(start:, money: spent(start, category)) }, since:) }
      .select { |_, history| history.months.any? { |some| !some.money.zero? } }
      .sort_by { |category, history| [-history.months.sum { |some| some.money.minor_units }, category.name] }.to_h
  end

  private

  def last_month = Date.current.beginning_of_month << 1

  # The first whole one, unless there isn't one yet.
  def first_month = [(since.day == 1) ? since : since.next_month.beginning_of_month, last_month].min

  def last_year? = (month << 12) >= since

  def usual_months = @usual_months ||= Trends.usual_months(month, since:)

  # The first day of each of the latest months that Tuppence knows about.
  def year
    this_month = Date.current.beginning_of_month
    (0...CategoryHistory::MONTHS).map { |back| this_month << back }.select { |start| start >= since.beginning_of_month }.reverse
  end

  def categories = @categories ||= @user.accounts.any_category.to_a

  def spending = categories.select { |category| category.kind == "spending" }

  def change_in(category)
    amount = spent(month, category)
    usual = usual_spent(category)
    return if amount.zero? && usual.zero?

    Change.new(category:, money: amount, usual:, last_year: (spent(month << 12, category) if last_year?), biggest: biggest[category.id])
  end

  def different?(change)
    size = change.difference.abs.minor_units
    size.positive? && size >= change.usual.abs.minor_units * DIFFERENT && size >= usual_spent.abs.minor_units * MATTERS
  end

  # What went to one category, or to all of them. Refunds come off it.
  def spent(start, category = nil) = money(category ? sums.fetch([category.id, start.strftime("%Y-%m")], 0) : sum_of("spending", start))

  def usual_spent(category = nil)
    money(Trends.middle(usual_months.map { |start| spent(start, category).minor_units })) if usual?
  end

  def sum_of(kind, start) = categories.select { |category| category.kind == kind }.sum { |category| sums.fetch([category.id, start.strftime("%Y-%m")], 0) }

  # What each category came to each month. Income leaves the ledger's side to reach the owner, so it's negative.
  def sums
    @sums ||= entries.where(movements: {date: [month << 12, Date.current << CategoryHistory::MONTHS].min.beginning_of_month..Date.current.end_of_month})
      .group(:account_id, Arel.sql("strftime('%Y-%m', movements.date)")).sum(:minor_units)
  end

  # The biggest payment in each category that month, by the category's id.
  def biggest
    @biggest ||= entries.where(movements: {date: month.all_month}, minor_units: 1..).includes(:movement).order(:minor_units, :id).index_by(&:account_id)
  end

  def entries = Entry.joins(:movement).where(movements: {user_id: @user.id}, currency:, account_id: categories.map(&:id))

  def money(minor_units) = Money.new(minor_units:, currency:)
end
