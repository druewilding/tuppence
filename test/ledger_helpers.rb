# Made-up accounts and movements. Needs SignInHelpers, for the owner.
module LedgerHelpers
  def add_account(name = "Everyday", currency: "DKK", kind: "current", opened_on: 1.year.ago.to_date, user: owner, **)
    user.accounts.create!(name:, currency:, kind:, opened_on:, **)
  end

  def add_movement(kind, amount, account:, user: owner, **)
    form = MovementForm.new(movement: user.movements.new(kind:), date: Date.current, description: "Something", account_id: account.id, amount:, **)
    raise form.errors.full_messages.to_sentence unless form.save

    form.movement
  end

  # Every entry there is adds up to nothing, in each currency and each movement.
  def assert_ledger_balances
    assert_empty Entry.group(:movement_id, :currency).sum(:minor_units).reject { |_, sum| sum.zero? }
    assert_empty Movement.where.missing(:entries)
  end
end
