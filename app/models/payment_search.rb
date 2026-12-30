# Finds single payments for an AI app, with the newest first. It only looks at what PayeeSummary lets that app see, so
# searching can't be used to guess a hidden name or number. MoneySearch is the one for the owner.
class PaymentSearch
  # `amounts` are in minor units, without a sign. Anything left out fits every payment.
  def initialize(user, show_names:, days: nil.., words: nil, amounts: nil.., currency: nil, direction: nil, categories: nil, accounts: nil, uncategorised_only: false)
    # Not only those days, as a refund may only be known as a shop's by an earlier payment there.
    @summary = PayeeSummary.new(user, uncategorised_only:, show_names:)
    @days = days
    @patterns = Spelling.patterns(words)
    @words = words.present?
    @amounts = amounts
    @currency = currency
    @direction = direction
    @categories = categories
    @accounts = accounts
  end

  # Those with a hidden name have none.
  def payments = @payments ||= @summary.payments.select { |payment| fits?(payment) }.sort_by { |payment| [payment.date, payment.movement_id] }.reverse

  private

  def fits?(payment)
    return false unless @days.cover?(payment.date)
    return false if @currency && payment.money.currency != @currency
    return false if @direction && payment.direction != @direction
    return false if @categories&.exclude?(payment.category)
    return false if @accounts&.exclude?(payment.account)

    @amounts.cover?(payment.money.abs.minor_units) && (!@words || (payment.name.present? && Spelling.says?(payment.name, @patterns)))
  end
end
