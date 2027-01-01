module TransfersHelper
  # Things to say to an AI app about them.
  ASKS = [
    "Which of my payments are really transfers?",
    "I moved money to my savings on Friday. Can you join it up?",
    "Are any payments to an account you can't see?"
  ].freeze

  # What an AI app said about one kind of transfer.
  def transfer_answer(item)
    joined = item["accepted"] ? "#{pluralize(item["transfers"], "transfer")} joined up" : "Not transfers"
    "“#{item["leaving_words"]}” to “#{item["arriving_words"]}” · #{joined}"
  end
end
