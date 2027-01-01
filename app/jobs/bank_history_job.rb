# Fetches older payments right after the owner has approved Monzo, as it only gives them for a few minutes. It keeps them
# until the owner has chosen where each account goes. Without them, the first fetch gets what it can.
class BankHistoryJob < ActiveJob::Base
  def perform(id)
    connection = BankConnection.approved.find_by(id:)
    source = BankSource.for(connection) if connection
    return unless source

    # The same source for all of them, as an account's payments also say what's in its pots.
    connection.bank_accounts.where(account_id: nil).order(:id).each do |bank_account|
      started = Time.current
      history = source.transactions(bank_account.uid)
      # They may have chosen while this was going on, which fetches everything by itself.
      BankAccount.where(id: bank_account.id, account_id: nil).update_all(history:, history_fetched_at: started)
    end
  rescue BankSource::Error => error
    logger.warn("Couldn't fetch older payments: #{error.code}")
  end
end
