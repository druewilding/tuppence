ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webauthn/fake_client"
require_relative "sign_in_helpers"
require_relative "connected_app_helpers"
require_relative "backup_helpers"
require_relative "ledger_helpers"
require_relative "bank_helpers"
require_relative "natwest_helpers"
require_relative "plan_helpers"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    setup do
      AttemptLimits::STORE.clear
      Doorkeeper::OAuth::ClientIdMetadataDocument.cache.clear
    end
  end
end

class ActionDispatch::IntegrationTest
  include SignInHelpers
  include ConnectedAppHelpers

  # Passkeys only work at the host in the settings.
  setup { host! "localhost" }
end
