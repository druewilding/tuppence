# Fetches one bank account's payments, and remembers how it went.
class BankFetchJob < ActiveJob::Base
  # They'd include the owner's IP address.
  self.log_arguments = false

  def perform(id, browser = {})
    bank_account = BankAccount.find_by(id:)
    return unless bank_account&.can_fetch?

    BankFetch.new(bank_account, browser:).call
  rescue BankSource::Error => error
    bank_account.bank_connection.update!(ended_at: Time.current) if error.ended?
    bank_account.update!(problem: error.message)
  rescue BankFetch::Failed => error
    bank_account.update!(problem: error.message)
  rescue => error
    # Only what kind of problem it was, since the rest could be about the owner's money.
    logger.error("Fetching from a bank failed: #{error.class}\n#{error.backtrace&.first(10)&.join("\n")}")
    bank_account&.update!(problem: "Something went wrong at my end, so I may not have everything.")
  ensure
    BankAccount.where(id:).update_all(fetching_since: nil)
  end
end
