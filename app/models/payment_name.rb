# What a payment is called: what the bank said, and the owner's own name for it if they've given it one. A bank can say "PAYPAL PAYMENT"
# about all sorts of things, and only the owner knows that one of them was Dropbox.
#
# It has the owner's words in it, so it's never for an AI app: PayeeSummary is for those.
PaymentName = Data.define(:bank, :own) do
  # `description` is what the movement is called, which is the bank's words until the owner changes them. Without a `bank_payment`, the
  # owner typed it in themselves. If they've only changed the capitals, one name is enough.
  def self.of(description, bank_payment)
    said = bank_payment&.description&.squish
    (said.nil? || said.casecmp?(description)) ? new(bank: description, own: nil) : new(bank: said, own: description)
  end

  def self.wrap(name) = name.is_a?(self) ? name : new(bank: name.to_s, own: nil)

  # Whether regular payments with this name were only found because of what the owner called them, as `key` is what they have in common.
  def self.from_owner?(key, name) = !key.nil? && name.to_s.downcase.end_with?("(#{key})")

  def initialize(bank:, own: nil) = super

  def to_s = own ? "#{bank} (#{own})" : bank

  # What payments with the same name from the owner have in common. It's the same as for one that the bank calls that.
  def own_key = own&.downcase

  # Whether either name has all of the other one's words. If the owner has named both, it's only those that count, as they know best.
  def same?(other)
    return MissedBills.same_words?(own, other.own) if own && other.own

    [bank, own].compact.product([other.bank, other.own].compact).any? { |one, another| MissedBills.same_words?(one, another) }
  end
end
