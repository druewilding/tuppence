# Fetching from all of the owner's banks at once, and how the last time went. Accounts that get their payments from files aren't in it.
class BankRound
  def initialize(user)
    @user = user
  end

  def any? = bank_accounts.any?

  # Even if there's nothing left to fetch from, the owner needs to know why.
  def anything_to_say? = any? || fetching.any? || failed.any?

  def start(browser: {})
    at = Time.current
    bank_accounts.each { |bank_account| bank_account.fetch_later(browser:, at:) }
  end

  # Those that are still going, whoever started them.
  def fetching = followed.select(&:fetching?)

  # When all those that worked had been fetched, or nil if one never has been.
  def fetched_at
    times = worked.map(&:last_fetched_at)
    times.min if times.all?
  end

  # What was new the last time, in all of them together, or nil if they weren't last fetched together.
  def added
    started = worked.map(&:last_tried_at).uniq
    return unless started.one? && worked.all? { |bank_account| bank_account.last_fetched_at&.>=(started.first) }

    worked.sum { |bank_account| bank_account.last_added.to_i }
  end

  # Those that didn't work the last time. If the bank has ended its approval, they can't be fetched any more.
  def failed = followed.select(&:problem)

  private

  def worked = bank_accounts.reject(&:problem)

  # A first fetch that would leave out older payments for good has to be started from the account's own page, which explains that.
  def bank_accounts
    @bank_accounts ||= followed.select { |bank_account| bank_account.can_fetch? && !bank_account.history_at_risk? && BankSource.for(bank_account.bank_connection) }
  end

  def followed = @followed ||= BankAccount.followed.includes(:account, :bank_connection).where(bank_connection: @user.bank_connections).order(:id).to_a
end
