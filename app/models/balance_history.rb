# What was in an account at the end of each day, for the last three months or since it was opened if that's later. The last
# day is today, so it always ends with the account's balance.
class BalanceHistory
  MONTHS = 3

  Day = Data.define(:date, :money)

  attr_reader :days

  # The history of each of these accounts, by id.
  def self.all(accounts)
    changes = Entry.joins(:movement).where(account: accounts).group(:account_id, Entry::COUNTS_FROM).sum(:minor_units)
    by_account = changes.group_by { |(id, _), _| id }
    accounts.to_h do |account|
      by_day = by_account.fetch(account.id, []).to_h { |(_, date), sum| [date.to_date, sum] }
      [account.id, new(account, by_day)]
    end
  end

  # `changes` is how much came or went on each day, in minor units.
  def initialize(account, changes)
    today = Date.current
    first = [account.opened_on, today.months_ago(MONTHS)].max
    # Every change has to count somewhere, or it wouldn't end with the balance.
    by_day = changes.each_with_object(Hash.new(0)) { |(date, sum), all| all[date.clamp(first, today)] += sum }

    so_far = 0
    @days = (first..today).map do |date|
      so_far += by_day[date]
      Day.new(date:, money: Money.new(minor_units: so_far, currency: account.currency))
    end
  end

  # It takes two days to make a line.
  def any? = days.many?

  # The latest day with the most in it, and with the least.
  def highest = days.reverse.max_by { |day| day.money.minor_units }

  def lowest = days.reverse.min_by { |day| day.money.minor_units }

  def changed? = highest.money != lowest.money

  def currency = days.first.money.currency

  def sparkline(**) = Sparkline.new(days.map { |day| day.money.minor_units }, **)
end
