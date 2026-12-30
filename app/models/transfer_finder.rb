# Finds payments that are really the owner moving money between their own accounts: the same amount, out of one and into
# another, a few days apart. Many things cost the same, so it only suggests them. Once the owner has accepted a kind of
# transfer, as a TransferRule, it joins the ones like it.
#
# Money that changes currency arrives as another amount. So then it looks for several, at a similar price each time.
#
# It leaves alone anything the owner has sorted or changed themselves, and payments to shops.
class TransferFinder
  # Money that leaves on a Friday usually arrives on the Monday, and later when there are bank holidays.
  LATEST = 7
  # Some banks work at weekends, so it can arrive before the other bank writes down that it left.
  EARLIEST = -3
  # Whoever changes the money often pays it out before the first bank writes down that it left, even over a long weekend.
  EXCHANGE_EARLIEST = -7
  # How many it takes before a different amount in another currency is worth asking about.
  ENOUGH_EXCHANGES = 3
  # How many of the latest ones say what the usual price is.
  LATEST_PRICES = 5

  # `sorted` is whether one of the owner's rules has put it in a category.
  Payment = Data.define(:id, :movement_id, :account_id, :date, :money, :words, :name, :kept_apart_from, :sorted)

  Pair = Data.define(:leaving, :arriving) do
    def days = (arriving.date - leaving.date).to_i

    def key = [leaving.account_id, arriving.account_id, leaving.words, arriving.words]

    def exchange? = leaving.money.currency != arriving.money.currency

    def price = ExchangePrice.new(leaving.money, arriving.money)

    # The surest first: the closest days, with money that arrived before it left at the end. That's normal when it changes
    # currency, though.
    def order = [(days.negative? && !exchange?) ? 1 : 0, days.abs, leaving.date, leaving.movement_id, arriving.movement_id]
  end

  # Pairs with the same accounts and words, which the owner can answer for all at once.
  Suggestion = Data.define(:key, :pairs) do
    def smallest = amounts.min_by(&:minor_units)

    def largest = amounts.max_by(&:minor_units)

    def latest = pairs.sort_by { |pair| pair.leaving.date }.reverse

    def exchange? = pairs.first.exchange?

    # The lowest and highest price, if it changes currency.
    def prices = pairs.map(&:price).minmax_by(&:value)

    private

    def amounts = pairs.map { |pair| pair.leaving.money.abs }
  end

  def initialize(user)
    @user = user
  end

  # Kinds of transfer that the owner hasn't said anything about yet, with the most frequent first.
  def suggestions
    chosen.except(*rules.map(&:key)).map { |key, pairs| Suggestion.new(key:, pairs:) }
      .sort_by { |suggestion| [-suggestion.pairs.size, suggestion.key] }
  end

  # Joins every pair like the ones the owner has accepted. Gives how many there were.
  def join
    rules.select(&:accepted).sum { |rule| chosen.fetch(rule.key, []).count { |pair| join_pair(pair, rule) } }
  end

  # Payments that look like one end of an accepted transfer, without the other end. The latest come first. It leaves out ones
  # that a rule says are to or from an account that Tuppence can't see.
  def one_sided
    accepted = rules.select(&:accepted)
    leaving = accepted.map { |rule| [rule.from_account_id, rule.leaving_words] }.to_set
    arriving = accepted.map { |rule| [rule.to_account_id, rule.arriving_words] }.to_set
    unseen = Entry.where(account: @user.accounts.unseen).pluck(:movement_id).to_set
    payments.select { |payment| payment.kept_apart_from.empty? && !unseen.include?(payment.movement_id) && (payment.money.negative? ? leaving : arriving).include?([payment.account_id, payment.words]) }
      .sort_by { |payment| [payment.date, payment.movement_id] }.reverse
  end

  private

  def rules = @rules ||= @user.transfer_rules.order(:id).to_a

  def join_pair(pair, rule)
    leaving, arriving = [pair.leaving, pair.arriving].map { |payment| @user.movements.find_by(id: payment.movement_id) }
    leaving && arriving && leaving.join(arriving, rule:)
  rescue ActiveRecord::ActiveRecordError => error
    # Nothing was changed, and it shouldn't get in the way of the others.
    Rails.logger.error("Joining a transfer failed: #{error.class}")
    false
  end

  # The pairs of each kind, with no payment in two of them. The most frequent kinds choose first, counting the ones that
  # are already joined, so that something that happens to cost the same one week can't take the place of a regular one.
  # Kinds the owner hasn't answered for choose too, so that accepting one joins exactly what it was shown with. The same
  # amount is a better sign than a similar price, so those choose before any that change currency.
  def chosen
    @chosen ||= begin
      used = Set.new
      possible.except(*rules.reject(&:accepted).map(&:key)).merge(possible_exchanges)
        .sort_by { |key, pairs| [pairs.first.exchange? ? 1 : 0, -(closest(pairs, Set.new).size + joined_already.fetch(key, 0)), pairs.map(&:order).min, key] }
        .to_h { |key, pairs| [key, closest(pairs, used)] }
        .reject { |key, pairs| pairs.empty? || (pairs.first.exchange? && pairs.size < ENOUGH_EXCHANGES && !accepted?(key)) }
    end
  end

  def accepted?(key) = accepted_rules.key?(key)

  def accepted_rules = @accepted_rules ||= rules.select(&:accepted).index_by(&:key)

  def joined_already
    @joined_already ||= @user.movements.where(transfer_rule: rules).group(:transfer_rule_id).count
      .transform_keys { |id| rules.find { |rule| rule.id == id }.key }
  end

  # Every two payments that could be the same money, by their accounts and words. A payment can be in several.
  def possible
    @possible ||= begin
      out, into = payments.partition { |payment| payment.money.negative? }
      into = into.group_by { |payment| payment.money.abs }
      out.flat_map { |leaving|
        into.fetch(leaving.money.abs, [])
          .select { |arriving| arriving.account_id != leaving.account_id && (EARLIEST..LATEST).cover?((arriving.date - leaving.date).to_i) }
          .reject { |arriving| leaving.kept_apart_from.include?(arriving.id) }
          .map { |arriving| Pair.new(leaving:, arriving:) }
      }.group_by(&:key)
    end
  end

  # The same for money that changed currency, leaving out any whose price isn't like the others of its kind. The owner has
  # to have accepted the kind if a rule has already found a category for either end.
  def possible_exchanges
    out, into = payments.partition { |payment| payment.money.negative? }
    into = into.group_by(&:date)
    refused = rules.reject(&:accepted).map(&:key).to_set
    pairs = out.flat_map do |leaving|
      ((leaving.date + EXCHANGE_EARLIEST)..(leaving.date + LATEST)).flat_map { |date| into.fetch(date, []) }
        .select { |arriving| arriving.money.currency != leaving.money.currency && !leaving.kept_apart_from.include?(arriving.id) }
        .map { |arriving| Pair.new(leaving:, arriving:) }
        .select { |pair| !refused.include?(pair.key) && (accepted?(pair.key) || (!leaving.sorted && !pair.arriving.sorted)) && pair.price.possible? }
    end
    pairs.group_by(&:key).to_h { |key, some|
      usual = usual_price(key, some)
      [key, some.select { |pair| pair.price.similar?(usual) }]
    }.compact_blank
  end

  # What it cost the last few times, or if none have been joined yet, what it costs in most of these.
  def usual_price(key, pairs)
    rule = accepted_rules[key]
    joined = rule ? rule.movements.where(kind: "transfer").newest_first.limit(LATEST_PRICES).includes(entries: :account) : []
    prices = joined.map { |movement| ExchangePrice.new(movement.leaving.money, movement.arriving.money) }
    ExchangePrice.usual(prices.presence || closest(pairs, Set.new).map(&:price))
  end

  # Picks pairs so that no payment is in two of them.
  def closest(pairs, used)
    pairs.sort_by(&:order).select do |pair|
      ids = [pair.leaving.movement_id, pair.arriving.movement_id]
      used.merge(ids) if ids.none? { |id| used.include?(id) }
    end
  end

  # What the bank sent that the owner hasn't sorted, though a rule may have, and that's still the same amount.
  def payments
    @payments ||= begin
      sorted = Entry.where(account: @user.accounts.categories).pluck(:movement_id).to_set
      BankTransaction.where(account: @user.accounts.money.active)
        .joins(movement: :entries).where("entries.account_id = bank_transactions.account_id AND entries.minor_units = bank_transactions.minor_units")
        .merge(Movement.not_sorted_by_owner(@user)).includes(:account).order(:id)
        .reject { |row| row.payment.shop? }
        .map { |row| Payment.new(id: row.id, movement_id: row.movement_id, account_id: row.account_id, date: row.date, money: row.payment.money, words: row.payment.kind_of_words, name: row.payment.description, kept_apart_from: row.kept_apart_from, sorted: sorted.include?(row.movement_id)) }
        .uniq(&:movement_id)
    end
  end
end
