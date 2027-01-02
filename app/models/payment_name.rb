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

  # As much of one as this app may see. `shown` is what it's told the bank said, or nil if that's hidden.
  def self.for_app(app, shown, called) = new(bank: shown.to_s, own: (HiddenNumbers.hide(called.own) if called.own && app.sees_own_names?))

  # Whether regular payments with this name were only found because of what the owner called them, as `key` is what they have in common.
  def self.from_owner?(key, name) = !bank_part(key, name).nil?

  # What the bank said in a name like that, in small letters, or nil if it isn't one. What's in a plan can have been shortened by #short.
  def self.bank_part(key, name)
    return if key.nil?

    name = name.to_s.downcase
    ending = [key, key.truncate(PaymentName::MOST_OF_OWN)].map { |own| " (#{own})" }.find { |some| name.end_with?(some) }
    name.delete_suffix(ending) if ending
  end

  # Whether a bank says the same each time, apart from numbers and dates. Either can have been shortened.
  def self.same_kind?(one, other)
    short, long = [one, other].sort_by { |name| name.end_with?(PaymentName::CUT) ? 0 : 1 }
    return BankPayment.kind_of(short) == BankPayment.kind_of(long) unless short.end_with?(PaymentName::CUT)

    # The last word may not be all there.
    whole = short.delete_suffix(PaymentName::CUT)
    BankPayment.kind_of(long).start_with?(BankPayment.kind_of(whole.rpartition(" ").first.presence || whole))
  end

  def initialize(bank:, own: nil) = super

  def to_s = own ? "#{bank} (#{own})" : bank

  # The same in no more than this many letters, for somewhere that has a limit. The owner's name stays at the end, as that's what tells it
  # from others that the bank says the same about.
  def short(most = 200)
    return bank.truncate(most) unless own

    ending = " (#{own.truncate(PaymentName::MOST_OF_OWN)})"
    "#{bank.truncate(most - ending.size)}#{ending}"
  end

  # What payments with the same name from the owner have in common. It's the same as for one that the bank calls that.
  def own_key = own&.downcase

  # Whether either name has all of the other one's words. If the owner has named both, it's only those that count, as they know best.
  def same?(other)
    return MissedBills.same_words?(own, other.own) if own && other.own

    [bank, own].compact.product([other.bank, other.own].compact).any? { |one, another| MissedBills.same_words?(one, another) }
  end
end

# How much of the owner's name #short keeps, and what shows that something has been cut off.
PaymentName::MOST_OF_OWN = 120
PaymentName::CUT = "..."
