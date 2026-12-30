source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1"
# Ruby builder API for klods components [https://github.com/druewilding/klods-ruby]
gem "klods-ruby"
# HAML template engine [https://github.com/haml/haml-rails]
gem "haml-rails"
# The original asset pipeline for Rails [https://github.com/rails/sprockets-rails]
gem "sprockets-rails"
# SQLite is the only database [https://github.com/sparklemotion/sqlite3-ruby]
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Lets Claude and other AI apps talk to Tuppence [https://github.com/modelcontextprotocol/ruby-sdk]
gem "mcp", "~> 1.15"
# Checks passkeys [https://github.com/cedarcode/webauthn-ruby]
gem "webauthn", "~> 3.5", ">= 3.5.2"

# Signs requests to Enable Banking [https://github.com/jwt/ruby-jwt]
gem "jwt", "~> 3.2", require: false

# Gives AI apps their own way in, with OAuth. See config/initializers/doorkeeper.rb.
gem "doorkeeper", "~> 6.0"
# Runs things on a timer, such as the nightly backup [https://github.com/rails/solid_queue]
gem "solid_queue", "~> 1.7"
# Sends backups to Amazon S3, or storage that works like it. Only loaded when it's needed.
# [https://github.com/aws/aws-sdk-ruby]
gem "aws-sdk-s3", "~> 1.250", require: false
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Reads files of payments downloaded from a bank [https://github.com/ruby/csv]
gem "csv", require: false

# Use Kredis to get higher-level data types in Redis [https://github.com/rails/kredis]
# gem "kredis"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[windows jruby]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Standard Ruby styling [https://github.com/standardrb/standard]
  gem "standard", ">= 1.35.1", require: false
end

group :development do
  # Deploys Tuppence to a server [https://kamal-deploy.org]
  gem "kamal", require: false

  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end
