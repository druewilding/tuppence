# What the tools for AI apps have in common.
module ToolAnswers
  AMOUNT = {
    type: "object",
    properties: {
      minor_units: {type: "integer", description: "The amount in the currency's smallest unit, such as øre or pence"},
      currency: {type: "string", description: "The ISO 4217 currency code"},
      formatted: {type: "string", description: "The same amount, ready to show"}
    },
    required: %w[minor_units currency formatted],
    additionalProperties: false
  }.freeze

  # What kind of thing payments are sorted into.
  SORTED_KIND = {type: "string", enum: Account::SORTED_KINDS, description: "'unseen' is an account that Tuppence can't see, so those are transfers rather than spending or income"}.freeze

  UNSEEN_NAME = "An account that Tuppence can't see (name hidden)"

  DAYS = {
    from: {type: "string", format: "date", description: "The first day to include, such as 2026-01-01. Leave it out to go back to the start"},
    to: {type: "string", format: "date", description: "The last day to include. Leave it out to go up to today"}
  }.freeze

  class BadDate < StandardError; end

  # The app that's asking, which belongs to the owner it's asking about.
  def connected_app(server_context) = ConnectedApp.find(server_context.auth_info.claims.fetch("connected_app_id"))

  # The same answer twice, since some apps only read the text.
  def answer_with(**answer) = MCP::Tool::Response.new([{type: "text", text: answer.to_json}], structured_content: answer)

  # What an app may call something that payments are sorted into. An account that Tuppence can't see may have a person's name.
  def sorted_name(account, app) = (account.unseen? && !app.sees_names?) ? UNSEEN_NAME : HiddenNumbers.hide(account.name)

  # The ones with this name, or with part of it if there aren't any, as people say "Lunar" for "Lunar: Spending". The block
  # gives the name that the app is shown.
  def called(name, things)
    things.select { |thing| yield(thing).casecmp?(name.squish) }.presence || things.select { |thing| part_of_name?(name, yield(thing)) }
  end

  # Something the app can put right.
  def problem(text) = MCP::Tool::Response.new([{type: "text", text:}], error: true)

  def amount(money) = {minor_units: money.minor_units, currency: money.currency, formatted: money.to_s}

  def days(from, to) = read_day(from)..read_day(to)

  private

  def part_of_name?(part, name)
    wanted, there = [part, name].map { |text| text.downcase.scan(/[[:alnum:]]+/) }
    wanted.any? && (wanted - there).empty?
  end

  def read_day(text)
    Date.strptime(text, "%Y-%m-%d") if text
  rescue Date::Error
    raise BadDate, "Dates need to be real ones, written like 2026-01-31."
  end
end
