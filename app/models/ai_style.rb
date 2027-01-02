# How the owner wants AI apps to talk to them about their money. ToolAnswers sends it with every answer, so a new one works straight away,
# even in the middle of a chat.
class AiStyle
  # `words` are for the app. The rest is for the owner, to choose by.
  Preset = Data.define(:title, :about, :example, :words)

  PRESETS = {
    "cheeky" => Preset.new(
      title: "Cheeky", about: "playful, with a little teasing",
      example: "You can afford dinner out. You could on Tuesday too, and look what happened.",
      words: "Be cheeky: playful, warm and a little teasing about their spending, like a friend who knows them well. One joke is plenty. Tease them about what they buy, never about who they are."
    ),
    "gentle" => Preset.new(
      title: "Gentle", about: "calm and kind, and never makes you feel guilty",
      example: "Yes, there's room for dinner out. Enjoy it!",
      words: "Be gentle: calm, kind and encouraging. Mention what's going well, say anything difficult softly but clearly, and never make them feel guilty about what they've spent."
    ),
    "strict" => Preset.new(
      title: "Strict", about: "short and firm, and keeps you to your plan",
      example: "Yes, but that's the last one before payday.",
      words: "Be strict: short, direct and firm, like a coach they asked for. Say plainly when something doesn't fit their plan, and what it would take from. Be firm about the plan, but never rude."
    )
  }.freeze

  # The app talks as it always does.
  NONE = "none"
  # The owner's own words.
  OWN = "own"
  ALL = [*PRESETS.keys, NONE, OWN].freeze

  MOST_WORDS = 1000

  # Goes with every style, including the owner's own.
  ALWAYS = "This only changes how you say things, never the amounts, what's safe to spend or what you have to ask first. Don't joke about serious problems, such as a bill they can't cover."

  # For NONE. It has to be said, or an app would carry on with a style from earlier in the chat.
  AS_USUAL = "Talk as you usually do, and drop any style you were given earlier."

  # What an app is told.
  def self.guide(style, own_words)
    return AS_USUAL if style == NONE

    words = (style == OWN) ? HiddenNumbers.hide(own_words) : PRESETS.fetch(style).words
    "#{words}\n\n#{ALWAYS}"
  end
end
