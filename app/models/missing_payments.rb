# Finds where payments are missing from an account that's filled from files. Each payment comes with the balance after it,
# so one day should end where the next one starts. It goes by what the bank said, so it doesn't matter what the owner has
# changed or deleted since.
class MissingPayments
  # They're missing somewhere from one day to the other, which can be the same day.
  Gap = Data.define(:after, :before)

  def initialize(account)
    @account = account
  end

  def gaps
    last_day = nil
    # What the last day could have ended with. It's only more than one amount if something was missing.
    ended_with = nil
    days.filter_map do |day, payments|
      after = payments.map(&:last)
      before = payments.map { |money, balance| balance - money }
      # Inside a day, each balance is both the end of one payment and the start of the next, whichever order they're in.
      # That leaves how the day started and ended, or neither if it ended up back where it was.
      starts, ends = without(before, after), without(after, before)
      follows = ended_with.nil? || (starts.presence || before).intersect?(ended_with)
      gap = Gap.new(after: follows ? day : last_day, before: day) unless follows && starts.size <= 1
      ended_with = ends.presence || (before & ended_with.to_a).presence || before
      last_day = day
      gap
    end
  end

  # What was in the account before this day's first payment. There's more than one answer if something is missing, and none
  # if the day ended up back where it was.
  def starts_of(day)
    payments = days.fetch(day, [])
    without(payments.map { |money, balance| balance - money }, payments.map(&:last)).map { |minor_units| Money.new(minor_units:, currency: @account.currency) }
  end

  private

  # Each payment's amount and the balance after it, for each day.
  def days
    @account.bank_transactions.where(source: FileAdder::SOURCE).order(:date, :id).group_by(&:date)
      .transform_values { |rows| rows.map { |row| [row.minor_units, Money.parse(row.details.dig("natwest", "balance"), @account.currency).minor_units] } }
  end

  # Takes one of these away for each of those.
  def without(these, those)
    counts = those.tally
    these.reject { |amount| counts[amount].to_i.positive? && (counts[amount] -= 1) }
  end
end
