# Two years of made-up payments for someone with an account here and one abroad. Needs SignInHelpers and LedgerHelpers.
module PlanHelpers
  # Someone paid on the last working day of each month, planning just after that.
  PAYDAY = Date.new(2026, 12, 30)

  def add_example_accounts
    @here = add_account("Here", opened_on: Date.new(2024, 12, 1), starting_balance: "500000")
    @abroad = add_account("Abroad", currency: "GBP", opened_on: Date.new(2024, 12, 1), starting_balance: "50000")
    @pocket = add_account("Pocket", opened_on: Date.new(2024, 12, 1))
  end

  # The days from two years back that fit, up to payday.
  def days(from: PAYDAY << 24, until_day: PAYDAY, &) = (from..until_day).select(&)

  def pay(account, amount, name, on, category: "Bills")
    money = Money.parse(amount, account.currency)
    id = owner.accounts.categories.find_by!(kind: "spending", name: category).id if category
    days_of(on).each { |date| record(account, "spending", money, name, date, id) }
  end

  def move(from, to, amount, on, arriving: amount)
    days_of(on).each do |date|
      owner.movements.new(kind: "transfer").record(description: "Transfer", date:, from:, to:, amount: Money.parse(amount, from.currency), arriving: Money.parse(arriving, to.currency))
    end
  end

  def earn(account, amount, name, on)
    days_of(on).each { |date| record(account, "income", Money.parse(amount, account.currency), name, date, nil) }
  end

  def working_month_ends = (0..24).map { |back| RegularPayments.last_working_day(PAYDAY << back) }.map { |date| [date, PAYDAY].min }

  private

  def days_of(on) = Array(on).select { |date| date <= Date.current }

  def record(account, kind, amount, description, date, category_id)
    ledger = category_id ? owner.accounts.find(category_id) : owner.ledger_account(kind)
    from, to = (kind == "income") ? [ledger, account] : [account, ledger]
    movement = owner.movements.new(kind:)
    raise movement.errors.full_messages.to_sentence unless movement.record(description:, date:, from:, to:, amount:)
  end
end
