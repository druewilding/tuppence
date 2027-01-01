# Runs every hour (config/recurring.yml), and fetches from the owner's banks if that's due.
class NightlyFetchJob < ActiveJob::Base
  def perform
    BankAccount.fetch_due
    BankAccount.forget_unused_history
  end
end
