# Fetching from all of the owner's banks at once, and how the last time went. Accounts that get their payments from files aren't in it.
class BankRound
  def initialize(user)
    @user = user
  end

  def any? = bank_accounts.any?

  def start(browser: {}) = bank_accounts.each { |bank_account| bank_account.fetch_later(browser:) }

  # Those that are still going, whoever started them.
  def fetching = followed.select(&:fetching?)

  # When all of them had been fetched, or nil if one never has been.
  def fetched_at
    times = bank_accounts.map(&:last_fetched_at)
    times.min if times.all?
  end

  # What was new the last time, in all of them together.
  def added = bank_accounts.sum { |bank_account| bank_account.last_added.to_i }

  # Those that didn't work the last time.
  def failed = bank_accounts.select(&:problem)

  private

  # A first fetch that would leave out older payments for good has to be started from the account's own page, which explains that.
  def bank_accounts
    @bank_accounts ||= followed.select { |bank_account| bank_account.can_fetch? && !bank_account.history_at_risk? && BankSource.for(bank_account.bank_connection) }
  end

  def followed = @followed ||= BankAccount.followed.includes(:account, :bank_connection).where(bank_connection: @user.bank_connections).order(:id).to_a
end
