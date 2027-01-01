# What's in each of the owner's buckets, added up afresh from what was put in and taken out.
#
# A bucket can have less than nothing in an account, if what a plan put in was changed after it had been taken out. It then keeps
# nothing back there.
class BucketMoney
  def initialize(user)
    @user = user
  end

  def buckets = @buckets ||= @user.buckets.includes(amounts: :account).order(:name).to_a

  # What a bucket has in one account.
  def in_account(bucket, account) = Money.new(minor_units: held.fetch([bucket.id, account.id], 0), currency: account.currency)

  # The accounts that a bucket has something in, or less than nothing.
  def accounts(bucket) = accounts_by_id.values.reject { |account| in_account(bucket, account).zero? }

  # All of a bucket, with one amount for each currency.
  def totals(bucket)
    accounts(bucket).group_by(&:currency).sort_by { |currency, _| @user.currency_order(currency) }.map { |currency, some| some.map { |account| in_account(bucket, account) }.sum(Money.new(minor_units: 0, currency:)) }
  end

  # How full it is, or nil if it has no goal.
  def progress(bucket) = bucket.goal && BucketProgress.new(bucket.goal, totals(bucket))

  # What buckets keep back in an account, altogether. `without` is what to leave out for each, by bucket id.
  def kept(account, without: {})
    minor_units = buckets.sum { |bucket| [in_account(bucket, account).minor_units - without.fetch(bucket.id, 0), 0].max }
    Money.new(minor_units:, currency: account.currency)
  end

  # What's in an account that isn't in a bucket or about to leave. It's less than zero if the buckets say more than there is.
  def free(account) = balance(account) - kept(account) - (expected[account.id] || Money.new(minor_units: 0, currency: account.currency))

  # The accounts that have less than their buckets say, with how much is missing.
  def short = accounts_by_id.values.select { |account| kept(account).positive? && free(account).negative? }.map { |account| [account, free(account).abs] }

  private

  # Minor units, by bucket and account.
  def held = @held ||= BucketEntry.where(bucket: buckets).group(:bucket_id, :account_id).sum(:minor_units)

  def expected = @expected ||= ExpectedPayment.totals(@user.expected_payments.waiting.includes(:account))

  def accounts_by_id = @accounts_by_id ||= @user.accounts.money.order(:name).index_by(&:id)

  def balance(account) = (@balances ||= Account.balances(accounts_by_id.values)).fetch(account.id)
end
