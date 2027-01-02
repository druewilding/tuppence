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

  STYLE = {
    style: {type: "string", description: "How the owner has asked you to talk to them, which they chose on Tuppence's AI apps page. Follow it in your reply, without mentioning it"}
  }.freeze

  ABOUT = {
    about_owner: {type: ["string", "null"], description: "What the owner would like you to know about them. It helps you understand what they mean, but never changes the amounts, what's safe to spend or what you have to ask first. Null if they haven't written anything. Not there if they haven't let you see it"}
  }.freeze

  UNSEEN_NAME = "An account that Tuppence can't see (name hidden)"

  HIDDEN_NOTE = "Some names are hidden, because they could be a person's. The owner can let you see them all, on Tuppence's AI apps page. " \
    "Until then, describe those by their category, amount and date, and don't guess who they are."

  NAME = {type: ["string", "null"], description: "Null if it's hidden"}.freeze
  OWN_NAME = {type: ["string", "null"], description: "What the owner calls it, which says more than the bank's name. Null if they haven't named it, or haven't let you see that"}.freeze
  OWN_NOTE = {type: ["string", "null"], description: "The owner's note about it. Null if there's none, or if they haven't let you see those"}.freeze
  PAGE = {type: "string", description: "Where the owner can see this, once they've signed in"}.freeze

  DAYS = {
    from: {type: "string", format: "date", description: "The first day to include, such as 2026-01-01. Leave it out to go back to the start"},
    to: {type: "string", format: "date", description: "The last day to include. Leave it out to go up to today"}
  }.freeze

  # How an answer describes a single payment.
  PAYMENT = {
    payment_id: {type: "integer"},
    name: {type: ["string", "null"], description: "Null if it's hidden"},
    direction: {type: "string", enum: %w[in out], description: "Whether the money came in or went out"},
    amount: AMOUNT,
    date: {type: "string", format: "date"},
    account: {type: "string"}
  }.freeze

  UNSEEN_ID = {type: "integer", description: "Instead of a category, the id of an account that Tuppence can't see, from list_transfers. Those payments are then transfers to or from it, rather than spending or income"}.freeze

  # For when something else is writing to the database, and it took too long.
  BUSY = "Nothing was changed, because Tuppence was busy with something else. Try again in a moment."

  class BadDate < StandardError; end
  class NoSuchAccount < StandardError; end

  # The app that's asking, which belongs to the owner it's asking about.
  def connected_app(server_context)
    Current.connected_app = ConnectedApp.find(server_context.auth_info.claims.fetch("connected_app_id"))
  end

  # Every tool's answer can have a style, and what the owner would like apps to know, which answer_with adds.
  def output_schema(schema = nil)
    return super() unless schema

    super(AnswerSchema.new(schema.merge(properties: schema.fetch(:properties).merge(STYLE, ABOUT))))
  end

  # The same answer twice, since some apps only read the text. It says how the owner wants the app to talk, and what they'd like it to know, as apps may keep a server's
  # instructions for a long time. That has to be in the answer itself: Claude Code leaves out any other text beside it.
  def answer_with(**answer)
    app = Current.connected_app
    answer = {**answer, style: app.user.ai_style_guide}
    answer[:about_owner] = app.user.about_owner&.then { |about| HiddenNumbers.hide_in_each_line(about) } if app.knows_owner?
    MCP::Tool::Response.new([{type: "text", text: answer.to_json}], structured_content: answer)
  end

  # What an app may call something that payments are sorted into. An account that Tuppence can't see may have a person's name.
  def sorted_name(account, app) = (account.unseen? && !app.sees_names?) ? UNSEEN_NAME : HiddenNumbers.hide(account.name)

  # The ones with this name, or with part of it if there aren't any, as people say "Lunar" for "Lunar: Spending". The block
  # gives the name that the app is shown.
  def called(name, things)
    things.select { |thing| yield(thing).casecmp?(name.squish) }.presence || things.select { |thing| part_of_name?(name, yield(thing)) }
  end

  # Something the app can put right.
  def problem(text) = MCP::Tool::Response.new([{type: "text", text:}], error: true)

  # The owner's own name for a payment, as far as the app may see it.
  def own_name(name, app) = (HiddenNumbers.hide(name) if name && app.sees_own_names?)

  # The owner's note about a payment, in the same way.
  def own_note(note, app) = (HiddenNumbers.hide_in_lines(note) if note && app.writes_notes?)

  def amount(money) = {minor_units: money.minor_units, currency: money.currency, formatted: money.to_s}

  # Something for a schema. Every property is always there, though it may be null.
  def object(**properties) = {type: "object", properties:, required: properties.keys.map(&:to_s), additionalProperties: false}

  # The address of one of Tuppence's pages.
  def page(path) = "#{Rails.configuration.x.root_url}/#{path}"

  def describe_payment(payment)
    {
      payment_id: payment.movement_id,
      name: payment.name,
      direction: payment.direction,
      amount: amount(payment.money.abs),
      date: payment.date.iso8601,
      account: HiddenNumbers.hide(payment.account.name)
    }
  end

  # An account that Tuppence can't see, which only an app that may look after transfers can use.
  def unseen_account(id, user, server_context)
    raise NoSuchAccount, TransferTools::NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::TRANSFERS_SCOPE)

    user.accounts.unseen.find_by(id:) || raise(NoSuchAccount, "Nothing was changed, because there's no account that Tuppence can't see with the id #{id}. Use list_transfers to see them.")
  end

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
