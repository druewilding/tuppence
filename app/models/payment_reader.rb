# Reads many payments at once, with only what's needed to say who they were to and what they were for. There can be years of
# them, and loading each movement with its entries, accounts and bank transactions takes about ten times as long.
#
# It only reads money in and out. Transfers and starting balances aren't to or from anyone.
class PaymentReader
  # `account` is the owner's, and `category` is what it's sorted into. `bank_payment` is nil if the owner typed it in.
  Row = Data.define(:movement_id, :kind, :date, :description, :rule_id, :account, :money, :category, :bank_payment)

  # In the same order as the movements.
  def self.read(user, movements) = new(user, movements).rows

  def initialize(user, movements)
    @user = user
    @movements = movements.where(kind: %w[spending income])
  end

  def rows
    @movements.pluck(:id, :kind, :date, :description, :category_rule_id).map do |id, kind, date, description, rule_id|
      sides = entries.fetch(id)
      account_id, minor_units, currency = sides.find { |side| accounts.fetch(side.first).money? }
      account = accounts.fetch(account_id)
      details = bank_details[id]
      Row.new(movement_id: id, kind:, date:, description:, rule_id:, account:, money: Money.new(minor_units:, currency:),
        category: sides.map { |side| accounts.fetch(side.first) }.find(&:sorted_into?), bank_payment: (BankPayment.new(details, account.currency) if details))
    end
  end

  private

  # Every account there is, with the ledger's own, by its id.
  def accounts = @accounts ||= Account.where(user: @user).index_by(&:id)

  def ids = @movements.reorder(nil).select(:id)

  def entries
    @entries ||= Entry.where(movement_id: ids).order(:id).pluck(:movement_id, :account_id, :minor_units, :currency)
      .group_by(&:first).transform_values { |rows| rows.map { |_, *side| side } }
  end

  # If there are several for one movement, it's the first.
  def bank_details = @bank_details ||= BankTransaction.where(movement_id: ids).order(id: :desc).pluck(:movement_id, :details).to_h
end
