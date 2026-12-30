# What's usual for one kind of transfer that changes currency: what it costs, and how many days apart its two ends are. The
# amounts don't match, so this is how to tell which payments belong together.
class ExchangePattern
  # How many days more or less than usual can be put down to weekends and bank holidays.
  NEARLY_USUAL = 3

  # One that the owner has already accepted.
  Joined = Data.define(:price, :days)

  # `joined` are the latest ones. If there aren't any, it's worked out from the pairs. `known_until` is the day of the latest
  # payment from each account.
  def initialize(pairs, joined:, known_until:)
    @pairs, @joined, @known_until = pairs, joined, known_until
  end

  # The pairs that could be right, with the surest first.
  def fitting
    similar.select { |pair| nearly_usual?(pair) || nothing_better_coming?(pair) }.sort_by { |pair| [oddness(pair, usual_days), *pair.order] }
  end

  private

  def similar = @similar ||= @pairs.select { |pair| pair.price.similar?(usual_price) }

  def usual_price
    @usual_price ||= ExchangePrice.usual((@joined.presence || TransferFinder.without_sharing(@pairs.sort_by { |pair| [pair.days.abs, *pair.order] })).map(&:price))
  end

  def usual_days
    @usual_days ||= begin
      days = (@joined.presence || TransferFinder.without_sharing(similar.sort_by { |pair| [oddness(pair, 0), *pair.order] })).map(&:days).sort
      days[days.size / 2]
    end
  end

  # A day more or less than usual counts as much as a price that's one per cent out. Prices hardly move in a week, so this
  # tells apart different amounts on nearly the same day, and the same amount in different weeks.
  def oddness(pair, days) = (pair.days - days).abs + 100 * pair.price.apart(usual_price)

  def nearly_usual?(pair) = (pair.days - usual_days).abs <= NEARLY_USUAL

  # Whether the end that either of them would usually go with should be here by now. Without this, one that's missing would
  # make every later one go with the wrong week.
  def nothing_better_coming?(pair)
    {pair.arriving.account_id => pair.leaving.date + usual_days, pair.leaving.account_id => pair.arriving.date - usual_days}
      .all? { |account_id, usual| @known_until.fetch(account_id) >= usual + NEARLY_USUAL }
  end
end
