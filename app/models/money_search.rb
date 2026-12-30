# Finds payments, shops, categories and accounts from a few words, or payments from an amount. It's only for the owner, as
# it looks at everything, including names and what the bank said.
class MoneySearch
  SHORTEST = 2
  LONGEST = 100
  # How many payments are shown. More words find fewer.
  MOST = 50

  # What may be beside an amount. Only some of it says which currency it is, as "kr" and "$" could be several.
  # A code can be right beside the number, but only a real one, as "ref123" isn't an amount.
  CURRENCY = /kr\.?|\$|£|€|\b[a-z]{3}\b|(?<![[:alpha:]])(?:#{Money::DECIMAL_PLACES.keys.join("|")})(?![[:alpha:]])/i

  attr_reader :text

  def initialize(user, text)
    @user = user
    @text = text.to_s.unicode_normalize.squish.first(LONGEST)
  end

  # One letter would find nearly everything.
  def any? = text.scan(/[[:alnum:]]/).size >= SHORTEST

  def count = found.size

  # The newest first.
  def movements
    @movements ||= @user.movements.where(id: found.first(MOST)).newest_first.includes(entries: :account).to_a
  end

  # The ones with several payments here, as a single one is already in the list.
  def shops
    @shops ||= Shop.all(@user, among: @user.movements.where(id: found)).select { |shop| shop.count > 1 && says?(shop.name) }
  end

  def categories = @categories ||= named(@user.accounts.categories.order(:name))

  def accounts = @accounts ||= named(@user.accounts.money.starred_first)

  def unseen_accounts = @unseen_accounts ||= named(@user.accounts.unseen.order(:name))

  def nothing? = [found, categories, accounts, unseen_accounts].all?(&:empty?)

  private

  # The ids, with the newest first. Only what's needed is loaded, as it looks through every payment there is.
  def found
    @found ||= if any?
      by_amount = ids_by_amount
      said = said_by_banks
      @user.movements.by_hand.newest_first.pluck(:id, :description)
        .select { |id, description| by_amount.include?(id) || says?([description, *said[id]].join("\n")) }.map(&:first)
    else
      []
    end
  end

  # The owner may have changed what a payment is called.
  def said_by_banks
    BankTransaction.joins(:movement).where(movements: {user_id: @user.id}).pluck(:movement_id, :details)
      .group_by(&:first).transform_values { |rows| rows.map { |_, details| said_in(details) } }
  end

  def said_in(details)
    [details.dig("creditor", "name"), details.dig("debtor", "name"), *Array(details["remittance_information"])].compact.join(" ")
  end

  def named(accounts) = any? ? accounts.select { |account| says?(account.name) } : []

  # Whether every word is somewhere in there, in any order.
  def says?(name)
    ways = [name, ActiveSupport::Inflector.transliterate(name)]
    patterns.any? && patterns.all? { |pattern| ways.any? { |way| way.match?(pattern) } }
  end

  # A number has to be a whole one, or it would be found in the middle of every long reference. That goes for "24.95" and
  # "£249" too.
  def patterns
    @patterns ||= text.split.filter_map do |word|
      next unless (pattern = Spelling.pattern(word).presence)

      letters = word.scan(/[[:alnum:]?]/)
      /#{"(?<!\\d)" if letters.first.match?(/\d/)}#{pattern}#{"(?!\\d)" if letters.last.match?(/\d/)}/i
    end
  end

  def ids_by_amount
    amounts.reduce(Entry.none) do |entries, (currency, range)|
      [range, -range.end..-range.begin].reduce(entries) { |some, units| some.or(Entry.where(currency:, minor_units: units)) }
    end.joins(:movement).where(movements: {user_id: @user.id}, account: @user.accounts.money).pluck(:movement_id).to_set
  end

  # What it could be in each currency the owner has. Without a decimal part, "249" finds 249.95 too.
  def amounts
    number = text.gsub(CURRENCY, " ").strip.delete_prefix("-")
    said = text[CURRENCY]&.upcase
    said = Money::SYMBOLS.find { |_, (before, _)| before == said }&.first || said
    currencies = @user.accounts.money.distinct.pluck(:currency)
    currencies &= [said] if Money::DECIMAL_PLACES.key?(said)
    currencies.filter_map do |currency|
      units = Money.parse(number, currency)&.minor_units
      next unless units

      whole = !number.match?(/[.,]\d{1,2}\z/)
      [currency, units..(whole ? units + 10**Money::DECIMAL_PLACES.fetch(currency) - 1 : units)]
    end
  end
end
