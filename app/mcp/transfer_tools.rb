# What the tools for the owner's transfers have in common. TransferFinder finds them, and TransferChange says which ones are.
module TransferTools
  include ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you look after their transfers, or the accounts that Tuppence can't see. If they'd like you to, they need to disconnect you from Tuppence, " \
    "connect you again, and leave the box about moving money between accounts ticked when Tuppence asks. Until then, point them to Tuppence's Transfers page."

  BUSY = "Nothing was changed, because Tuppence was busy with something else. Try again in a moment."

  HIDDEN_NOTE = "Some names are hidden, because they could be a person's. Describe those by their accounts, amounts and dates, and don't guess who they are."

  ANSWERS = {
    type: "object",
    properties: {
      answers: {
        type: "array",
        minItems: 1,
        maxItems: TransferChange::MOST,
        items: {
          type: "object",
          properties: {
            suggestion_id: {type: "string", description: "From list_transfers. Leave it out if there are payment ids"},
            leaving_payment_id: {type: "integer", description: "For a kind of transfer that Tuppence hasn't suggested: one payment that left an account, from find_payments"},
            arriving_payment_id: {type: "integer", description: "The payment where the same money arrived in another account"},
            transfer: {type: "boolean", description: "True if they're transfers. False leaves that suggestion as money out and money in, and Tuppence won't ask again"}
          },
          required: %w[transfer],
          additionalProperties: false
        }
      }
    },
    required: %w[answers],
    additionalProperties: false
  }.freeze

  END_OF_PAIR = {
    type: "object",
    properties: ToolAnswers::PAYMENT.slice(:payment_id, :name, :amount, :date),
    required: %w[payment_id name amount date],
    additionalProperties: false
  }.freeze

  # How an answer describes one kind of transfer.
  KIND = {
    from_account: {type: "string"},
    to_account: {type: "string"},
    changes_currency: {type: "boolean", description: "If so, the amounts don't match, so the owner should check each pair"},
    price: {type: ["string", "null"], description: "What each one cost, with any fees, if it changes currency"},
    times: {type: "integer", description: "How many pairs there are"},
    pairs: {
      type: "array",
      description: "The latest ones",
      items: {type: "object", properties: {left: END_OF_PAIR, arrived: END_OF_PAIR}, required: %w[left arrived], additionalProperties: false}
    }
  }.freeze

  NOTE = {type: ["string", "null"]}.freeze

  # What the tools for trying answers out and for giving them answer with.
  ANSWERED = {
    type: "object",
    properties: {
      answers: {
        type: "array",
        items: {
          type: "object",
          properties: {transfer: {type: "boolean"}, **KIND},
          required: ["transfer", *KIND.keys.map(&:to_s)],
          additionalProperties: false
        }
      },
      note: NOTE
    },
    required: %w[answers note],
    additionalProperties: false
  }.freeze

  class NotAllowed < StandardError; end
  class BadAnswer < StandardError; end

  private

  def transfers_app(server_context)
    raise NotAllowed, NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::TRANSFERS_SCOPE)

    connected_app(server_context)
  end

  def explaining_problems
    yield
  rescue NotAllowed, BadAnswer => error
    problem(error.message)
  rescue TransferChange::Problem => error
    problem("Nothing was changed. #{error.message}")
  rescue ActiveRecord::StatementTimeout
    # Even a preview writes to the database before it takes everything back.
    problem(BUSY)
  end

  # Stands for a kind of transfer without saying its words, which can be a person's name. Nobody can work them out from it.
  def suggestion_id(key) = OpenSSL::HMAC.hexdigest("SHA256", Rails.application.key_generator.generate_key("transfer suggestions"), key.to_json).first(20)

  # What an app sent, as TransferChange takes it.
  def read_answers(answers, user)
    finder = TransferFinder.new(user)
    suggested = finder.suggestions.map(&:key).index_by { |key| suggestion_id(key) }
    keys = answers.map { |answer| [read_key(answer, finder, suggested), answer[:transfer]] }
    refuse("Two of those answers are about the same kind of transfer") if keys.uniq(&:first).size < keys.size
    keys.to_h
  end

  def read_key(answer, finder, suggested)
    ends = answer.values_at(:leaving_payment_id, :arriving_payment_id)
    refuse("Each answer needs either a suggestion_id or both payment ids") unless answer.key?(:suggestion_id) ? ends.none? : ends.all?
    if answer[:suggestion_id]
      return suggested[answer[:suggestion_id]] || refuse("There's no suggestion with the id #{answer[:suggestion_id]} any more. Use list_transfers to see them")
    end

    refuse("Only a suggestion can be turned down, as Tuppence isn't asking about those payments") unless answer[:transfer]
    finder.kind_of(*ends) || refuse("Payments #{ends.first} and #{ends.last} can't be joined up. They have to be from the bank, in two of the owner's accounts, and about a week apart at most, for the same " \
      "amount or about the same worth in another currency. They also can't have been sorted by the owner or kept apart")
  end

  # If the two payments that an app gave don't go together after all, it should hear about it.
  def check_pairs(answers, found, user)
    finder = nil
    answers.each do |answer|
      next unless answer[:leaving_payment_id]

      finder ||= TransferFinder.new(user)
      ends = answer.values_at(:leaving_payment_id, :arriving_payment_id)
      joined = found.fetch(finder.kind_of(*ends)).any? { |pair| [pair.leaving.movement_id, pair.arriving.movement_id] == ends }
      refuse("Payments #{ends.first} and #{ends.last} wouldn't be joined to each other, as others like them fit better") unless joined
    end
  end

  def refuse(problem) = raise(BadAnswer, "Nothing was changed. #{problem}.")

  # The names that an app may see, by the movements' ids.
  def visible_names(app) = PayeeSummary.new(app.user, show_names: app.sees_names?).names

  def own_accounts(user) = user.accounts.money.index_by(&:id)

  def describe_kind(key, pairs, names, accounts, most:)
    from, to = accounts.values_at(*key.first(2))
    latest = pairs.sort_by { |pair| [pair.leaving.date, pair.leaving.movement_id] }.reverse
    exchange = pairs.any?(&:exchange?)
    {
      from_account: HiddenNumbers.hide(from.name), to_account: HiddenNumbers.hide(to.name), changes_currency: exchange,
      price: (ExchangePrice.range(pairs.map(&:price).minmax_by(&:value)) if exchange), times: pairs.size,
      pairs: latest.first(most).map { |pair| {left: describe_end(pair.leaving, names), arrived: describe_end(pair.arriving, names)} }
    }
  end

  def describe_end(payment, names) = {payment_id: payment.movement_id, name: names[payment.movement_id], amount: amount(payment.money.abs), date: payment.date.iso8601}

  # What the tools for trying answers out and for giving them say.
  def describe_answers(answers, found, app)
    names, accounts = visible_names(app), own_accounts(app.user)
    described = answers.map { |key, accepted| {transfer: accepted, **describe_kind(key, found.fetch(key), names, accounts, most: PreviewTransfersTool::PAIRS)} }
    {answers: described, note: note(described)}
  end

  def note(described) = (HIDDEN_NOTE if described.any? { |kind| kind[:pairs].any? { |pair| pair.values.any? { |side| side[:name].nil? } } })
end
