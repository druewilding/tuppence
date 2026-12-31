# The owner puts money in a bucket or takes some out, in one account. The rest of it is what's spare there, or another bucket.
class BucketMove
  include ActiveModel::Model
  include ActiveModel::Attributes

  WAYS = {"in" => "Put money in", "out" => "Take money out"}.freeze

  attribute :way, :string, default: "in"
  attribute :amount, :string
  attribute :account_id, :integer
  attribute :other_id, :integer
  attr_accessor :bucket

  validates :way, inclusion: {in: WAYS.keys}
  validate :it_makes_sense

  def self.too_much(account, free)
    free.positive? ? "is too much, as #{account.name} only has #{free} that isn't in a bucket or about to leave" : "is too much, as everything in #{account.name} is in a bucket or about to leave"
  end

  # Moves what a bucket has from one of its accounts to another, for when the owner has moved the real money. Gives what was moved, or
  # nil if it no longer makes sense.
  def self.even_out(bucket, to_id)
    bucket.user.with_lock do
      even = BucketMoney.new(bucket.user).evens(bucket).find { |some| some.to.id == to_id.to_i }
      next unless even

      bucket.entries.create!(account: even.from, minor_units: -even.money.minor_units, name: "Moved to #{even.to.name}", made_on: Date.current)
      bucket.entries.create!(account: even.to, minor_units: even.money.minor_units, name: "Moved from #{even.from.name}", made_on: Date.current)
      even
    end
  end

  # One at a time, so that the same money can't go in two buckets.
  def save
    bucket.user.with_lock do
      next false unless valid?

      into, from = (way == "in") ? [bucket, other] : [other, bucket]
      from&.entries&.create!(account:, minor_units: -money.minor_units, name: into ? "Moved to #{into.name}" : "Taken out", made_on: Date.current)
      into&.entries&.create!(account:, minor_units: money.minor_units, name: from ? "Moved from #{from.name}" : "Put in", made_on: Date.current)
      true
    end
  end

  def money = account && Money.parse(amount.to_s, account.currency)

  # Closed ones too, as a bucket may still say that it has something there.
  def accounts = @accounts ||= bucket.user.accounts.money.starred_first.select { |account| !account.closed? || !held.in_account(bucket, account).zero? }

  def account = accounts.find { |some| some.id == account_id }

  def others = @others ||= bucket.user.buckets.where.not(id: bucket.id).order(:name).to_a

  def other = others.find { |some| some.id == other_id }

  private

  def held = @held ||= BucketMoney.new(bucket.user)

  def it_makes_sense
    # It may have changed since the page was opened.
    @held = nil
    return errors.add(:account_id, "needs choosing") unless account
    return errors.add(:other_id, "isn't here any more, so choose something else") if other_id && !other
    return errors.add(:amount, "can't be blank") if amount.blank?
    return errors.add(:amount, "doesn't look like an amount. Try something like 1234.50") unless money
    return errors.add(:amount, "needs to be more than zero") unless money.positive?

    from = (way == "in") ? other : bucket
    if from
      has = held.in_account(from, account)
      errors.add(:amount, has.positive? ? "is too much, as #{from.name} only has #{has} in #{account.name}" : "is too much, as #{from.name} has nothing in #{account.name}") if (has - money).negative?
    elsif (held.free(account) - money).negative?
      errors.add(:amount, self.class.too_much(account, held.free(account)))
    end
  end
end
