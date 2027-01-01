# Fetches older payments right after the owner has approved Monzo, as it only gives them for a few minutes. It keeps them
# until the first fetch, once the owner has chosen where each account goes. Without them, that fetch gets what it can.
class BankHistoryJob < ActiveJob::Base
  # Soon, as there's only a few minutes. What had already arrived is kept.
  retry_on(BankSource::Error, wait: 10.seconds, attempts: 5) { |job, error| job.logger.warn("Couldn't fetch older payments: #{error.code}") }

  def perform(id)
    connection = BankConnection.approved.find_by(id:)
    source = BankSource.for(connection) if connection
    return unless source

    problem = nil
    # The same source for all of them, as an account's payments also say what's in its pots.
    connection.bank_accounts.where(account_id: nil).or(connection.bank_accounts.where(last_fetched_at: nil)).order(:id).each do |bank_account|
      # An earlier try got everything.
      next if bank_account.whole_history? && bank_account.history_fetched_at > connection.created_at

      started = Time.current
      payments = source.transactions(bank_account.uid, partly: true)
      bank_account.keep_history(payments, reached: source.reached(bank_account.uid), at: started)
      problem ||= source.stopped_by(bank_account.uid)
    end
    # After being that slow, the few minutes are over.
    raise problem if problem && problem.code != "TOO_SLOW"
  rescue ActiveRecord::RecordNotFound
    # The owner has disconnected it.
  end
end
