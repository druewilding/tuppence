# What the owner wants to see first: their starred accounts, how the plan is going, and anything that needs them.
class Overview
  # How many accounts to show until the owner has starred some.
  UNSTARRED = 5
  LATEST = 5
  POTS = 4
  # Two rows.
  BUCKETS = 6
  MOST_LATE = 3
  MOST_MISSED = 3
  # Payments can take a few days to come through, more over a weekend.
  LATE_AFTER = 4.days

  # An account with what's in it, and what's left in the plan if it's in one.
  Line = Data.define(:account, :balance, :history, :left)

  def initialize(user)
    @user = user
  end

  def starred? = @user.accounts.money.active.starred.exists?

  def lines
    @lines ||= begin
      accounts = @user.accounts.money.active.starred_first
      accounts = (starred? ? accounts.starred : accounts.limit(UNSTARRED)).to_a
      balances = Account.balances(accounts)
      histories = BalanceHistory.all(accounts)
      accounts.map { |account| Line.new(account:, balance: balances.fetch(account.id), history: histories.fetch(account.id), left: left[account.id]) }
    end
  end

  # Everything the owner has, in each currency. With only one account, that's its balance again.
  def totals = @totals ||= @user.accounts.money.active.many? ? @user.balances : []

  # The same one that the Plan page opens.
  def plan = @plan ||= @user.current_plan

  # The last one, if it's time to make the next.
  def plan_to_follow
    return @plan_to_follow if defined?(@plan_to_follow)

    @plan_to_follow = @user.plan_to_follow
  end

  # Whether there's a plan to make, even if it's the first.
  def time_to_plan? = plan.nil? || !plan_to_follow.nil?

  # The accounts whose plan doesn't fit any more, with how much they're short.
  def short = summaries.select { |summary| summary.left.negative? }.map { |summary| [summary.account, summary.left.abs] }

  # The accounts that run out before payday, even if the plan fits.
  def short_on_the_way = @short_on_the_way ||= plan ? PlanAhead.short(plan, summaries) : []

  # Everyday spending, with whatever's closest to running out first.
  def pots = summaries.flat_map { |summary| summary.pots.values.flatten }.select { |row| row.line.kind == "category" }.sort_by { |row| -row.share }.first(POTS)

  # The first few, in the same order as on their own page.
  def buckets = bucket_money.buckets.first(BUCKETS)

  def bucket_money = @bucket_money ||= BucketMoney.new(@user)

  # What should have been paid, or have arrived, by now. Something that's paid several times only says when it starts, so it's left out.
  def late
    @late ||= summaries.flat_map { |summary| [*summary.to_pay, *summary.to_arrive] }
      .select { |row| !row.arriving && row.line.times == 1 && row.line.due_on && row.line.due_on <= Date.current - LATE_AFTER }
      .sort_by { |row| row.line.due_on }.first(MOST_LATE)
  end

  # Regular payments that should have been here by now, and that the plan doesn't keep track of.
  def missed_bills = @missed_bills ||= MissedBills.new(@user, history:).all.first(MOST_MISSED)

  # Big bills that don't come often, while there's still time to put something aside.
  def bills_soon = @bills_soon ||= BillsAhead.new(@user, history:).soon

  # What the owner has spent, or is about to, that hasn't arrived. The newest first, so that they see what they've just added.
  def expected_payments = @expected_payments ||= @user.expected_payments.waiting.includes(:account, :category).order(id: :desc).limit(LATEST).to_a

  # How this month's spending is going, in the main or busiest currency that has enough whole months to compare it with.
  def pace
    return @pace if defined?(@pace)

    @pace = currencies.lazy.map { |currency| SpendingPace.new(@user, currency:) }.find(&:any?)
  end

  # The bill with a new price that makes the most difference, up or down, while that's news. The main currency comes
  # first, then busier ones, and in each of them one that's sure comes before one that isn't.
  def price_change
    return @price_change if defined?(@price_change)

    @price_change = currencies.lazy.filter_map { |currency| PriceChange.all(@user, currency:).select(&:news?).max_by { |change| [change.sure? ? 1 : 0, change.extra_per_year.abs.minor_units] } }.first
  end

  # From whichever days they were, as banks are often a day or more behind.
  def latest = @latest ||= @user.movements.by_hand.includes(entries: :account, bank_transactions: :account).newest_first.limit(LATEST).to_a

  private

  # It takes a while to work out, so both of those share it.
  def history = @history ||= RegularPayments.new(@user, @user.accounts.money.active)

  def currencies = @currencies ||= Trends.currencies(@user)

  def summaries = @summaries ||= plan ? plan.ordered_accounts.map { |account| PlanSummary.new(plan, account) } : []

  def left = @left ||= summaries.to_h { |summary| [summary.account.id, summary.left] }
end
