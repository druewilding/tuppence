# Fetches one bank account's payments, and remembers how it went. The token says which fetch this is: if the account has
# been given a different one since, or none, this one isn't wanted any more.
class BankFetchJob < ActiveJob::Base
  # They'd include the owner's IP address.
  self.log_arguments = false

  def perform(id, token, browser = {})
    this_fetch = BankAccount.where(id:, fetch_token: token)
    bank_account = this_fetch.first
    return unless bank_account&.can_fetch?

    BankAccount.fetch_started(token)
    BankFetch.new(bank_account, browser:).call
  rescue BankFetch::Replaced
    # Whatever replaced it says how things are now.
  rescue BankSource::Error => error
    bank_account.bank_connection.update!(ended_at: Time.current) if error.ended? && this_fetch.exists?
    this_fetch.update_all(problem: error.message)
  rescue BankFetch::Failed => error
    this_fetch.update_all(problem: error.message)
  rescue => error
    # Only what kind of problem it was, since the rest could be about the owner's money.
    logger.error("Fetching from a bank failed: #{error.class}\n#{error.backtrace&.first(10)&.join("\n")}")
    this_fetch&.update_all(problem: "Something went wrong at my end, so I may not have everything.")
  ensure
    this_fetch&.update_all(fetching_since: nil, fetch_token: nil)
  end
end
