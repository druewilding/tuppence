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
  end
end
