# Finds single payments for an AI app, with the newest first. It only looks at what PayeeSummary lets that app see, so
# searching can't be used to guess a hidden name or number. MoneySearch is the one for the owner.
class PaymentSearch
  # `amounts` are in minor units, without a sign. Anything left out fits every payment.
  def initialize(user, show_names:, show_own_names: false, show_notes: false, days: nil.., words: nil, amounts: nil.., currency: nil, direction: nil, categories: nil, accounts: nil, uncategorised_only: false)
    @summary = PayeeSummary.new(user, days:, uncategorised_only:, show_names:, show_own_names:, show_notes:)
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

  def says?(payment) = [payment.name, payment.own_name, payment.own_note].compact_blank.then { |names| names.any? && Spelling.says?(names.join("\n"), @patterns) }

  def fits?(payment)
    return false if @currency && payment.money.currency != @currency
    return false if @direction && payment.direction != @direction
    return false if @categories&.exclude?(payment.category)
    return false if @accounts&.exclude?(payment.account)

    @amounts.cover?(payment.money.abs.minor_units) && (!@words || says?(payment))
  end
end
