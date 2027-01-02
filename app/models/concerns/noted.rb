# Something with a `note` that the owner wrote about it, for only them to see.
module Noted
  extend ActiveSupport::Concern

  LONGEST = 1000

  included do
    # Browsers send line breaks as two characters.
    normalizes :note, with: ->(note) { note.gsub(/\r\n?/, "\n").strip.presence }
  end

  class_methods do
    # One note with everything that's in these, for when two things become one.
    def both_notes(*notes) = normalize_value_for(:note, notes.compact.uniq.join("\n"))

    # Whether the owner left the note in a form as it was when they opened it. Browsers change its line breaks.
    def same_note?(note, was) = normalize_value_for(:note, note.to_s) == normalize_value_for(:note, was.to_s)
  end
end
