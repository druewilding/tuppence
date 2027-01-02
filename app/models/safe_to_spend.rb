# What the owner can spend from each account until payday, going by their plan: what's in it, without what still has to be
# paid, is for everyday spending, is put aside or in a bucket, or is expected to leave. It's careful, so money that's on its way doesn't count until it arrives.
# That makes it less than Plan#left while something is. Without a plan there are only balances, as anything else is a guess.
class SafeToSpend
  # `pay`, `everyday`, `aside`, `arriving` and `pots` are nil for an account that isn't in the plan. `ahead` is a
  # PlanAhead::Short if it runs out before payday, and otherwise nil. `checked_on` is when Tuppence last asked its bank, or was given its newest file, and `latest_payment_on` is the latest payment it has from them. A quiet account can be
  # up to date even if that was a while ago. `expected` has been spent, but is still in the balance.
  Line = Data.define(:account, :balance, :expected, :checked_on, :latest_payment_on, :pay, :everyday, :aside, :arriving, :pots, :ahead) do
    def planned? = !pay.nil?

    # Never less than nothing. `status` says why there's nothing.
    def amount = (at_least_nothing(spare) if planned?)

    # The same as Plan#left, so it's less than zero if the plan doesn't fit.
    def once_arrived = (spare + arriving if planned?)

    # "waiting" is fine: the plan fits, but some of what it's for has to come from money that's on its way. "short" is when that
    # isn't enough either.
    def status
      return unless planned?
      return "short" if once_arrived.negative?

      spare.negative? ? "waiting" : "fits"
    end

    def short_by = (once_arrived.abs if status == "short")

    # What this account adds to the total. One that's waiting takes nothing from the others, but one that's short does.
    def towards_total = (status == "short") ? once_arrived : amount

    private

    # What's here now, without everything the plan needs.
    def spare = balance - expected - pay - everyday - aside

    def at_least_nothing(money) = money.with(minor_units: [money.minor_units, 0].max)
  end

  # What's left of an amount for everyday spending, and how much went over it.
  Pot = Data.define(:category, :name, :left, :over)

  # The same category in every account with one currency. `per_week` is what's left, spread evenly until payday.
  SharedPot = Data.define(:name, :left, :over, :per_week)

  Total = Data.define(:amount, :expected, :arriving, :once_arrived, :pots)

  # `only` is the accounts to say it for, or every open one if it's left out.
  # `expected_days` is whether `ahead` can give the days of expected payments.
  def initialize(user, only: nil, expected_days: true)
    @user = user
    @only = only
    @expected_days = expected_days
  end

  def plan = @plan ||= @user.current_plan

  # Each account, with the ones in the plan first.
  def lines
    @lines ||= begin
      accounts = @user.accounts.money.active.includes(:bank_account, :file_imports).starred_first.to_a
      accounts &= @only if @only
      planned = plan ? plan.account_ids : []
      balances = Account.balances(accounts)
      accounts.partition { |account| planned.include?(account.id) }.flatten
        .map { |account| line(account, balances.fetch(account.id), planned: planned.include?(account.id)) }
    end
  end

  # The accounts in the plan together, with one total for each currency.
  def totals
    lines.select(&:planned?).group_by { |line| line.account.currency }.sort_by { |currency, _| @user.currency_order(currency) }.map do |currency, some|
      together = sum(some.map(&:towards_total), currency)
      Total.new(amount: together.with(minor_units: [together.minor_units, 0].max), expected: sum(some.map(&:expected), currency), arriving: sum(some.map(&:arriving), currency), once_arrived: sum(some.map(&:once_arrived), currency), pots: shared_pots(some.flat_map(&:pots), currency))
    end
  end

  private

  def line(account, balance, planned:)
    checked_on = account.bank_account&.last_fetched_at&.to_date || FileImport.newest(account.file_imports.select(&:imported?))&.imported_at&.to_date
    known = {account:, balance:, expected: expected.fetch(account.id) { sum([], account.currency) }, checked_on:, latest_payment_on: latest_payments[account.id]}
    return Line.new(**known, pay: nil, everyday: nil, aside: nil, arriving: nil, pots: nil, ahead: nil) unless planned

    summary = PlanSummary.new(plan, account)
    coming, going = summary.rows.partition(&:coming_in?)
    everyday = going.select { |row| row.line.kind == "category" }
    aside = going.select { |row| row.used_bit_by_bit? && row.line.kind != "category" }
    pay, everyday_left, aside_left, arriving = [going - everyday - aside, everyday, aside, coming].map { |rows| sum(rows.map(&:still), account.currency) }
    pots = everyday.map { |row| Pot.new(category: row.line.category, name: row.line.category&.name || row.line.name, left: row.still, over: row.done.over) }
    Line.new(**known, pay:, everyday: everyday_left, aside: aside_left + plan.in_buckets(account), arriving:, pots:, ahead: PlanAhead.new(plan, summary, expected_days: @expected_days).short)
  end

  def shared_pots(pots, currency)
    pots.group_by { |pot| pot.category || pot.name }.values.map do |same|
      left = sum(same.map(&:left), currency)
      SharedPot.new(name: same.first.name, left:, over: sum(same.map(&:over), currency), per_week: plan.per_week(left))
    end
  end

  # Up to payday, like Plan#expected_payments.
  def expected
    @expected ||= begin
      waiting = @user.expected_payments.waiting.includes(:account)
      ExpectedPayment.totals(plan ? waiting.where(paid_on: ..plan.ends_on) : waiting)
    end
  end

  def latest_payments = @latest_payments ||= BankTransaction.where(account: @user.accounts.money).group(:account_id).maximum(:date)

  def sum(amounts, currency) = amounts.sum(Money.new(minor_units: 0, currency:))
end
