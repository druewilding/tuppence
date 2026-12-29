# A calendar month of money coming and going, in all of the owner's accounts or in one of them.
class MoneyMonth
  attr_reader :start, :account

  # From an address, such as "2026-12". Anything else is this month.
  def self.parse_start(text)
    Date.strptime(text, "%Y-%m") if text.to_s.match?(/\A\d{4}-\d{2}\z/)
  rescue Date::Error
    nil
  end

  def initialize(user, start: nil, account: nil)
    @user = user
    @account = account
    @start = (start || Date.current).beginning_of_month
  end

  def movements = @movements ||= all.where(date: start.all_month).includes(entries: :account).newest_first.to_a

  # Money in and out in each currency, such as {"DKK" => {in: …, out: …}}. Transfers aren't either.
  def totals
    sums = Entry.joins(:movement, :account)
      .where(movements: {user_id: @user.id, date: start.all_month}, accounts: {kind: %w[income spending]})
      .group(:currency, "accounts.kind").sum(:minor_units)

    sums.keys.map(&:first).uniq.sort.index_with do |currency|
      # Income leaves the ledger's side to reach the owner, so it's negative there.
      {in: Money.new(minor_units: -sums.fetch([currency, "income"], 0), currency:),
       out: Money.new(minor_units: sums.fetch([currency, "spending"], 0), currency:)}
    end
  end

  # The nearest month before this one with something in it, if there is one.
  def previous = all.where(date: ...start).maximum(:date)&.beginning_of_month

  # The nearest one after it, or this month.
  def following
    return if start >= Date.current.beginning_of_month

    (all.where(date: start.next_month..).minimum(:date) || Date.current).beginning_of_month
  end

  private

  # Starting balances only matter on their own account's page.
  def all
    account ? @user.movements.where(id: account.entries.select(:movement_id)) : @user.movements.by_hand
  end
end
