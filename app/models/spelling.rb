# Finds words the way a bank may have written them. Banks often garble letters that aren't in English, so "føtex" can
# arrive as "FOETEX" or "F?TEX".
module Spelling
  LETTERS = {"ø" => "oe", "ö" => "oe", "å" => "aa", "æ" => "ae", "ä" => "ae", "ü" => "ue"}.freeze
  # The other way around, such as "oe" for "ø" or "ö".
  PAIRS = LETTERS.group_by(&:last).transform_values { |some| some.map(&:first) }.freeze
  GARBLED = "[^[:alnum:][:space:]]"
  # What banks put instead of a letter, when there's another one after it. Other punctuation could be between two words.
  MID_WORD = "[?±\uFFFD][[:alpha:]]"
  # A question mark stands for any letter, so that words copied from a bank work too.
  ANY_LETTER = "(?:ae|oe|aa|[^[:space:]])"

  # The text of a pattern for these words, in this order. Spaces and punctuation don't matter, so "7-eleven" finds
  # "7 ELEVEN" too.
  def self.pattern(text)
    words(text).map { |word| word.scan(/#{PAIRS.keys.join("|")}|./o).map { |letter| spelled(letter) }.join }.join("[^[:alnum:]]*")
  end

  # A pattern for each word, for `says?`. A number has to be a whole one, or it would be found in the middle of every long
  # reference. That goes for "24.95" and "£249" too.
  def self.patterns(text)
    text.to_s.unicode_normalize.split.filter_map do |word|
      next unless (pattern = pattern(word).presence)

      letters = word.scan(/[[:alnum:]?]/)
      /#{"(?<!\\d)" if letters.first.match?(/\d/)}#{pattern}#{"(?!\\d)" if letters.last.match?(/\d/)}/i
    end
  end

  # Whether every word is somewhere in there, in any order.
  def self.says?(name, patterns)
    ways = [name, ActiveSupport::Inflector.transliterate(name)]
    patterns.any? && patterns.all? { |pattern| ways.any? { |way| way.match?(pattern) } }
  end

  def self.words(text) = text.to_s.downcase.scan(/[[:alnum:]?]+/)

  def self.spelled(letter)
    return ANY_LETTER if letter == "?"
    return "(?:#{[letter, *PAIRS[letter], GARBLED].join("|")})" if PAIRS.key?(letter)
    return letter if letter.ascii_only?

    ways = [letter, LETTERS[letter], ActiveSupport::Inflector.transliterate(letter, "")].compact_blank.uniq
    "(?:#{[*ways, GARBLED].join("|")})"
  end
  private_class_method :spelled
end
