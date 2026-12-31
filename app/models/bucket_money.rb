# What's in each of the owner's buckets, worked out afresh from what was put in and the payments that came out. `expected` payments
# in a bucket's category count as if they were here, as in a plan.
#
# A bucket can have less than nothing in an account, when something was paid from there with money that it has in another
# one, or didn't have at all. It then keeps nothing back there.
class BucketMoney
  # What payments have taken out of a bucket, by account id. A refund puts it back.
  def self.spending(bucket)
    Entry.where(movement: bucket.movements, account: bucket.user.accounts.money).group(:account_id).sum(:minor_units)
  end

  def initialize(user, expected: user.expected_payments.waiting.to_a)
    @user = user
    @expected = expected
  end

  def buckets = @buckets ||= @user.buckets.includes(:category, amounts: :account).order(:name).to_a

  # What a bucket has in one account.
  def in_account(bucket, account) = Money.new(minor_units: held.dig(bucket.id, account.id) || 0, currency: account.currency)

  # The accounts that a bucket has something in, or less than nothing.
  def accounts(bucket) = accounts_by_id.values.reject { |account| in_account(bucket, account).zero? }

  # All of a bucket, with one amount for each currency.
  def totals(bucket)
    accounts(bucket).group_by(&:currency).sort.map { |currency, some| some.map { |account| in_account(bucket, account) }.sum(Money.new(minor_units: 0, currency:)) }
  end

  # What buckets keep back in an account, altogether. `without` is what to leave out for each, by bucket id.
  def kept(account, without: {})
    minor_units = buckets.sum { |bucket| [in_account(bucket, account).minor_units - without.fetch(bucket.id, 0), 0].max }
    Money.new(minor_units:, currency: account.currency)
  end

  # What's in an account that isn't in a bucket or about to leave. It's less than zero if the buckets say more than there is.
  def free(account)
    leaving = @expected.select { |some| some.account_id == account.id }.sum(&:minor_units)
    balance(account) - kept(account) - Money.new(minor_units: leaving, currency: account.currency)
  end

  # The accounts that have less than their buckets say, with how much is missing.
  def short = accounts_by_id.values.select { |account| kept(account).positive? && free(account).negative? }.map { |account| [account, free(account).abs] }

  # Where a bucket could take what it's short of in one account, if it has some in another with the same currency.
  Even = Data.define(:from, :to, :money)

  def evens(bucket)
    below, above = accounts(bucket).partition { |account| in_account(bucket, account).negative? }
    below.filter_map do |to|
      from = above.select { |account| account.currency == to.currency }.max_by { |account| in_account(bucket, account).minor_units }
      Even.new(from:, to:, money: Money.new(minor_units: [in_account(bucket, from), in_account(bucket, to)].map { |money| money.minor_units.abs }.min, currency: to.currency)) if from
    end
  end

  def for_category(id) = id && buckets.find { |bucket| bucket.category_id == id }

  # The expected payments that will come out of a bucket.
  def expected(bucket) = @expected.select { |some| comes_out?(bucket, some) }

  # Whether a payment comes out of a bucket, so that nothing else has to pay for it.
  def pays_for?(movement) = movement_ids.include?(movement.id)

  def expects?(expected) = buckets.any? { |bucket| comes_out?(bucket, expected) }

  private

  def comes_out?(bucket, expected) = !bucket.category_id.nil? && expected.category_id == bucket.category_id && expected.paid_on >= bucket.counts_from

  def movement_ids = @movement_ids ||= buckets.flat_map { |bucket| bucket.movements.ids }.to_set

  # Minor units, by bucket and then account.
  def held
    @held ||= Hash.new { |all, id| all[id] = Hash.new(0) }.tap do |all|
      BucketEntry.where(bucket: buckets).group(:bucket_id, :account_id).sum(:minor_units).each { |(bucket_id, account_id), sum| all[bucket_id][account_id] += sum }
      buckets.each do |bucket|
        self.class.spending(bucket).each { |account_id, sum| all[bucket.id][account_id] += sum }
        expected(bucket).each { |some| all[bucket.id][some.account_id] -= some.minor_units }
      end
    end
  end

  def accounts_by_id = @accounts_by_id ||= @user.accounts.money.order(:name).index_by(&:id)

  def balance(account) = (@balances ||= Account.balances(accounts_by_id.values)).fetch(account.id)
end
