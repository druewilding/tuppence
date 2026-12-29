# Which details each bank fills in, and how often, for improving how Tuppence reads them. It never says what's in them,
# so it's safe to share.
class BankReport
  def self.lines = new.lines

  def lines
    Account.where(id: BankTransaction.select(:account_id)).order(:id).each_with_index.flat_map do |account, index|
      payments = account.bank_transactions.pluck(:details)
      texts = payments.map { |details| BankPayment.new(details, account.currency).words.to_s.downcase }.uniq
      references = payments.filter_map { |details| details["entry_reference"].presence }
      [
        "Account #{index + 1}: #{payments.size} payments, #{references.size - references.uniq.size} repeated references",
        "  different texts: #{texts.size}, or #{texts.uniq { |text| text.gsub(/\d/, "") }.size} without their numbers",
        *payments.flat_map { |details| filled_in(details).uniq }.tally.sort.map { |field, count| "  #{field}: #{count}" }
      ]
    end
  end

  private

  def filled_in(value, name = nil)
    case value
    when Hash then value.flat_map { |key, inner| filled_in(inner, [name, key].compact.join(".")) }
    when Array then value.flat_map { |inner| filled_in(inner, "#{name}[]") }
    else value.to_s.present? ? [name] : []
    end
  end
end
