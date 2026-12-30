require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
# require "active_storage/engine"
require "action_controller/railtie"
# require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
# require "action_cable/engine"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Tuppence
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    config.action_view.default_form_builder = "ApplicationFormBuilder"

    # Turbo's routes for native mobile apps, which Tuppence doesn't have.
    config.turbo.draw_routes = false

    # Everything a self-hoster can change is in config/tuppence.yml.
    config.x.tuppence = config_for(:tuppence)
    config.time_zone = config.x.tuppence.time_zone

    # Release please changes it for each release.
    config.x.version = File.read(File.expand_path("../version.txt", __dir__)).strip

    # Where Tuppence is, for AI apps. What they're given only works here, so it comes from the settings rather
    # than from whatever address a request used.
    host = config.x.tuppence.host.downcase
    config.x.root_url = (host == "localhost") ? "http://localhost:#{ENV.fetch("PORT", 3000)}" : "https://#{host}"
    config.x.mcp_url = "#{config.x.root_url}/mcp"
  end
end
