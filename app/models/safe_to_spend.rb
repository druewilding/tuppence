# What the owner can spend from each account until payday, going by their plan: what's in it, without what still has to be
# paid, is for everyday spending or is put aside. It's careful, so money that's on its way doesn't count until it arrives.
# That makes it less than Plan#left while something is. Without a plan there are only balances, as anything else is a guess.
class SafeToSpend
  # `pay`, `everyday`, `aside`, `arriving` and `pots` are nil for an account that isn't in the plan. `checked_on` is when
  # Tuppence last asked its bank, or was given a file, and `latest_payment_on` is the latest payment it has from them. A quiet account can be
  # up to date even if that was a while ago.
  Line = Data.define(:account, :balance, :checked_on, :latest_payment_on, :pay, :everyday, :aside, :arriving, :pots) do
    def planned? = !pay.nil?

    def amount = (balance - pay - everyday - aside if planned?)

    # The same as Plan#left.
    def once_arrived = (amount + arriving if planned?)
  end

  # What's left of an amount for everyday spending, and how much went over it.
  Pot = Data.define(:category, :name, :left, :over)

  Total = Data.define(:amount, :arriving) do
    def once_arrived = amount + arriving
  end

  # `only` is the accounts to say it for, or every open one if it's left out.
  def initialize(user, only: nil)
    @user = user
    @only = only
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
    lines.select(&:planned?).group_by { |line| line.account.currency }.sort.map do |currency, some|
      Total.new(amount: sum(some.map(&:amount), currency), arriving: sum(some.map(&:arriving), currency))
    end
  end

  private

  def line(account, balance, planned:)
    checked_on = account.bank_account&.last_fetched_at&.to_date || account.file_imports.filter_map(&:imported_at).max&.to_date
    known = {account:, balance:, checked_on:, latest_payment_on: latest_payments[account.id]}
    return Line.new(**known, pay: nil, everyday: nil, aside: nil, arriving: nil, pots: nil) unless planned

    coming, going = PlanSummary.new(plan, account).rows.partition(&:coming_in?)
    everyday = going.select { |row| row.line.kind == "category" }
    aside = going.select { |row| row.used_bit_by_bit? && row.line.kind != "category" }
    pay, everyday_left, aside_left, arriving = [going - everyday - aside, everyday, aside, coming].map { |rows| sum(rows.map(&:still), account.currency) }
    pots = everyday.map { |row| Pot.new(category: row.line.category, name: row.line.category&.name || row.line.name, left: row.still, over: row.done.over) }
    Line.new(**known, pay:, everyday: everyday_left, aside: aside_left, arriving:, pots:)
  end

  def latest_payments = @latest_payments ||= BankTransaction.where(account: @user.accounts.money).group(:account_id).maximum(:date)

  def sum(amounts, currency) = amounts.sum(Money.new(minor_units: 0, currency:))
end
