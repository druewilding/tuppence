# Lets AI apps add to what the owner would like them to know, or take something out, if the owner has said they may. AboutChange does it.
class ChangeAboutOwnerTool < MCP::Tool
  extend ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you see or change what they've written about themselves. If they'd like you to, they need to disconnect you from Tuppence, connect you again, " \
    "and leave the box about that ticked when Tuppence asks. They can also write it themselves, on Tuppence's AI apps page."

  LINES = {type: "array", maxItems: AboutChange::MOST, items: {type: "string", minLength: 1, maxLength: AboutChange::LONGEST_LINE}}.freeze

  tool_name "change_about_owner"
  title "Change what apps know about the owner"
  description <<~TEXT.squish
    Adds to what the owner would like AI apps to know about them, or takes something out. Every answer has all of it as about_owner, for each app that they let see it, in every chat.
    Use it when they ask you to remember something, or when they've told you something that would help from now on and have said yes to adding it, such as who or what a name in their notes is, or what they're saving up for.
    Unless they asked you to remember it, show them the line first and wait for them to say yes. Don't ask about things that don't matter for their money, and don't keep asking.
    Only add what they've told you themselves, never what you've guessed, or read in the names of payments.
    Write short lines with one thing in each, as close to their own words as you can. What they said about a single payment belongs in its note, with write_notes.
    To change a line, remove it and add the new one in the same call. If one has a problem, nothing is changed. The owner can change it all themselves on Tuppence's AI apps page, and undo what you did there.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      add: LINES.merge(description: "Lines to add, such as \"Biscuit is my rabbit\""),
      remove: LINES.merge(items: {type: "string", minLength: 1, maxLength: User::MOST_ABOUT}, description: "Lines to take out, exactly as they are in about_owner. Only if the owner wants them gone or changed")
    },
    additionalProperties: false
  )

  output_schema(
    **object(
      added: {type: "array", items: {type: "string"}, description: "Leaves out any that were there already"},
      removed: {type: "array", items: {type: "string"}}
    )
  )

  class << self
    def call(server_context:, add: [], remove: [])
      return problem(NOT_ALLOWED) unless server_context.auth_info.scope?(McpEndpoint::ABOUT_SCOPE)
      return problem("Nothing was changed. Give at least one line to add or remove.") if add.empty? && remove.empty?

      change = AboutChange.make(connected_app(server_context), add:, remove:)
      answer_with(**[:added, :removed].to_h { |which| [which, change ? change.public_send(which).map { |line| HiddenNumbers.hide(line) } : []] })
    rescue AboutChange::Problem => error
      problem("Nothing was changed. #{error.message}")
    rescue ActiveRecord::StatementTimeout
      problem(ToolAnswers::BUSY)
    end
  end
end
