# A calendar month of money coming and going, in all of the owner's accounts, or in one account or category.
class MoneyMonth
  attr_reader :start, :account, :category

  # From an address, such as "2026-12". Anything else is this month.
  def self.parse_start(text)
    Date.strptime(text, "%Y-%m") if text.to_s.match?(/\A\d{4}-\d{2}\z/)
  rescue Date::Error
    nil
  end

  def initialize(user, start: nil, account: nil, category: nil)
    @user = user
    @account = account
    @category = category
    @start = (start || Date.current).beginning_of_month
  end

  def movements = @movements ||= all.where(date: start.all_month).includes(entries: :account, bank_transactions: :account).newest_first.to_a

  # Money in and out in each currency, such as {"DKK" => {in: …, out: …}}. Transfers aren't either. Refunds come off
  # what went out, which is negative if more came back.
  def totals
    sums = Entry.joins(:movement, :account)
      .where(movements: {user_id: @user.id, date: start.all_month}, accounts: {kind: %w[income spending]})
      .group(:currency, "accounts.kind").sum(:minor_units)

    sums.keys.map(&:first).uniq.sort_by { |currency| @user.currency_order(currency) }.index_with do |currency|
      # Income leaves the ledger's side to reach the owner, so it's negative there.
      {in: Money.new(minor_units: -sums.fetch([currency, "income"], 0), currency:),
       out: Money.new(minor_units: sums.fetch([currency, "spending"], 0), currency:)}
    end
  end

  # What went to each category of this kind, or came from it, as pairs such as [Groceries, 45.00kr]. The biggest come
  # first in each currency. Spending is negative if more was refunded than spent.
  def by_category(kind)
    sign = (kind == "income") ? -1 : 1
    category_sums
      .filter_map { |(id, currency), sum| [categories_by_id[id], Money.new(minor_units: sign * sum, currency:)] if categories_by_id[id].kind == kind }
      .sort_by { |category, money| [@user.currency_order(money.currency), -money.minor_units, category.name] }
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
    one = account || category
    one ? @user.movements.where(id: one.entries.select(:movement_id)) : @user.movements.by_hand
  end

  def category_sums
    @category_sums ||= Entry.joins(:movement)
      .where(movements: {user_id: @user.id, date: start.all_month}, account_id: categories_by_id.keys)
      .group(:account_id, :currency).sum(:minor_units)
  end

  def categories_by_id
    @categories_by_id ||= (category ? [category] : @user.accounts.any_category).index_by(&:id)
  end
end
