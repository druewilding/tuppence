ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# Otherwise they're loaded by the first request, and /mcp would keep whichever address that test was pretending to have.
Rails.application.reload_routes_unless_loaded
require "webauthn/fake_client"
require_relative "sign_in_helpers"
require_relative "connected_app_helpers"
require_relative "backup_helpers"
require_relative "ledger_helpers"
require_relative "bank_helpers"
require_relative "monzo_helpers"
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

    # Gives a class another method of its own until the block ends.
    def replace_method(owner, name, body)
      replacement = Module.new { define_method(name, &body) }
      owner.singleton_class.prepend(replacement)
      yield
    ensure
      replacement.remove_method(name)
    end
  end
end

class ActionDispatch::IntegrationTest
  include SignInHelpers
  include ConnectedAppHelpers

  # Passkeys only work at the host in the settings.
  setup { host! "localhost" }
end
