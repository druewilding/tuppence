# Lets AI apps write what the owner tells them in the notes on payments, if the owner has said they may. NoteChange does it.
class WriteNotesTool < MCP::Tool
  extend ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you see or write their notes. If they'd like you to, they need to disconnect you from Tuppence, connect you again, " \
    "and leave the box about their notes ticked when Tuppence asks. Until then, they can write one themselves, on the payment's page in Tuppence."

  class BadNotes < StandardError; end

  tool_name "write_notes"
  title "Write notes"
  description <<~TEXT.squish
    Writes the owner's notes on payments, such as who they were with or what was good about it. Both payments that have arrived and ones they're still expecting can have one.
    Use it when they tell you more about something they've bought. Do it straight away, without asking first, and say what you wrote.
    If you're only just adding the expected payment, put the note in add_expected_payments instead. It's copied to the real payment when that arrives.
    Only write what they've told you, as close to their own words as you can, and leave out what has nothing to do with the payment.
    What you send replaces the whole note. If there's an own_note already, which find_payments and list_expected_payments show, keep what it says and add to it, unless they want it changed. Leave note empty to take it away, but only if they ask.
    Send them all at once: if one has a problem, none are changed. The owner can undo each batch on Tuppence's Money page.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      notes: {
        type: "array",
        minItems: 1,
        maxItems: NoteChange::MOST,
        items: {
          type: "object",
          properties: {
            payment_id: {type: "integer", description: "A payment that has arrived, from find_payments. Give either this or expected_id"},
            expected_id: {type: "integer", description: "The id of a payment they're expecting, from add_expected_payments or list_expected_payments. It still works if that has just arrived"},
            note: {type: "string", maxLength: Noted::LONGEST, description: "All of what the note should say. Empty to take it away"}
          },
          required: %w[note],
          additionalProperties: false
        }
      }
    },
    required: %w[notes],
    additionalProperties: false
  )

  output_schema(
    **object(
      notes: {
        type: "array",
        items: object(
          payment_id: {type: ["integer", "null"], description: "Null if it hasn't arrived yet"},
          expected_id: {type: ["integer", "null"], description: "Null if you gave a payment_id"},
          own_note_before: ToolAnswers::OWN_NOTE.merge(description: "Null if there was none"),
          own_note: ToolAnswers::OWN_NOTE.merge(description: "Null if there's none now"),
          changed: {type: "boolean", description: "False if it said that already"}
        )
      },
      changes_in_all: {type: "integer"}
    )
  )

  class << self
    def call(server_context:, notes:)
      return problem(NOT_ALLOWED) unless server_context.auth_info.scope?(McpEndpoint::NOTES_SCOPE)

      app = connected_app(server_context)
      wanted = notes.map { |some| read(some, server_context) }
      raise BadNotes, "Each payment can only be there once." if wanted.uniq { |kind, id, _| [kind, id] }.size < wanted.size

      change = NoteChange.make(app, wanted)
      changed = change ? change.items.index_by { |item| item.values_at("movement_id", "expected_id") } : {}
      answer = wanted.map { |kind, id, text| describe(app, kind, id, changed) }
      answer_with(notes: answer, changes_in_all: changed.size)
    rescue BadNotes, NoteChange::Problem => error
      problem("Nothing was changed. #{error.message}")
    rescue ActiveRecord::StatementTimeout
      problem(ToolAnswers::BUSY)
    end

    private

    def read(some, server_context)
      raise BadNotes, "Give each note either a payment_id or an expected_id." unless some.key?(:payment_id) ^ some.key?(:expected_id)
      return ["movement", some[:payment_id], some[:note]] if some.key?(:payment_id)
      raise BadNotes, ExpectedPaymentTools::NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::EXPECTED_SCOPE)

      ["expected", some[:expected_id], some[:note]]
    end

    def describe(app, kind, id, changed)
      expected = app.user.expected_payments.find(id) if kind == "expected"
      now = (expected || app.user.movements.find(id)).note
      item = changed[expected ? [nil, id] : [id, nil]]
      {
        payment_id: expected ? expected.movement_id : id, expected_id: expected&.id,
        own_note_before: own_note(item ? item["before"] : now, app), own_note: own_note(now, app), changed: !item.nil?
      }
    end
  end
end
