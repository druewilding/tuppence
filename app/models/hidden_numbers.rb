# Takes account numbers, and anything that could be one, out of text before an AI app sees it. That includes phone
# numbers, card numbers and sort codes. It hides too much rather than too little.
module HiddenNumbers
  HIDDEN = "[number hidden]"

  # Two letters and two digits, then the rest, with or without spaces: DK00 0000 0000 0012 34.
  IBAN = /\b[A-Z]{2}\d{2}(?:[[:space:]]?[A-Z0-9]{4}){2,7}(?:[[:space:]]?[A-Z0-9]{1,3})?\b/i
  # Six digits or more, however they're spaced out or punctuated.
  LONG = /\d(?:[^[:alnum:]]{0,3}\d){5,}/

  def self.hide(text) = hide_in_lines(text).squish

  # The same for something with several lines, which keeps them.
  def self.hide_in_lines(text)
    text.to_s
      .gsub(IBAN) { |found| (found.count("0-9") >= 8) ? HIDDEN : found }
      .gsub(LONG, HIDDEN)
  end

  def self.any?(text) = hide_in_lines(text) != text.to_s
end
