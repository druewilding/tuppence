# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn,
  # One-time codes, and what passkeys send.
  :code, :credential, :challenge,
  # What an AI app sends to match an answer to its request.
  /\Astate\z/,
  # What the owner writes about their money.
  "account.name", "bank_account.name", "category.name", "unseen_account.name", "movement.description", :amount, :arriving, :starting_balance, :typed_name,
  :leaving_words, :arriving_words, "rule.words", :at_least, :at_most
]
