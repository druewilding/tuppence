# Ends an approval that another one has replaced, so that it can't be used any more.
class BankCloseJob < ActiveJob::Base
  self.log_arguments = false

  # After that, it ends by itself in time.
  retry_on(BankSource::Error, wait: 10.minutes, attempts: 5) { |job, error| job.logger.warn("Couldn't close a replaced bank connection: #{error.code}") }

  def perform(session_id)
    BankSource.current&.close(session_id)
  end
end
