# Each category, with how many payments it has and what they add up to in each currency. Empty ones are included.
class CategoryTotals
  include Enumerable

  def initialize(user, days: nil..)
    @user = user
    @days = days
  end

  # Gives the category, the number of payments and the sums.
  def each
    entries = Entry.joins(:movement).where(movements: {user_id: @user.id, date: @days}, account: @user.accounts.any_category)
    sums = entries.group(:account_id, :currency).sum(:minor_units)
    counts = entries.group(:account_id).distinct.count(:movement_id)

    @user.accounts.any_category.order(:kind, :name).each do |category|
      # Income leaves the ledger's side to reach the owner, so it's negative there.
      sign = (category.kind == "income") ? -1 : 1
      own = sums.filter_map { |(id, currency), sum| Money.new(minor_units: sign * sum, currency:) if id == category.id }
      yield category, counts.fetch(category.id, 0), own.sort_by { |money| @user.currency_order(money.currency) }
    end
  end
end
