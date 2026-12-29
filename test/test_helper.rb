ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webauthn/fake_client"
require_relative "sign_in_helpers"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    setup { AttemptLimits::STORE.clear }
  end
end

class ActionDispatch::IntegrationTest
  include SignInHelpers

  # Passkeys only work at the host in the settings.
  setup { host! "localhost" }
end
