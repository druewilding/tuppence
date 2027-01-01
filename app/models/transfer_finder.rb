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
  # How many of the latest ones say what's usual.
  LATEST_JOINED = 5

  Payment = Data.define(:id, :movement_id, :account_id, :date, :money, :words, :name, :kept_apart_from)

  Pair = Data.define(:leaving, :arriving) do
    def days = (arriving.date - leaving.date).to_i

    def key = [leaving.account_id, arriving.account_id, leaving.words, arriving.words]

    def exchange? = leaving.money.currency != arriving.money.currency

    def price = ExchangePrice.new(leaving.money, arriving.money)

    # The surest first: the closest days, with money that arrived before it left at the end. If it changes currency, an
    # ExchangePattern knows better.
    def order = [days.negative? ? 1 : 0, days.abs, leaving.date, leaving.movement_id, arriving.movement_id]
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

  # Picks pairs so that no payment is in two of them, from ones that have the surest first.
  def self.without_sharing(pairs, used = Set.new)
    used = used.dup
    pairs.select do |pair|
      ids = [pair.leaving.movement_id, pair.arriving.movement_id]
      used.merge(ids) if ids.none? { |id| used.include?(id) }
    end
  end

  # The movements without a category that are one side of a transfer. The other side may still turn up, so they don't need sorting.
  def self.waiting_for_other_side(user) = new(user, among: Movement.uncategorised(user)).one_sided.map(&:movement_id)

  # `among` is for looking at fewer payments, when only some of them matter.
  def initialize(user, among: Movement.not_sorted_by_owner(user))
    @user = user
    @among = among
  end

  # Kinds of transfer that the owner hasn't said anything about yet, with the most frequent first.
  def suggestions
    chosen.except(*rules.map(&:key)).map { |key, pairs| Suggestion.new(key:, pairs:) }
      .sort_by { |suggestion| [-suggestion.pairs.size, suggestion.key] }
  end

  # The pairs of one kind, by its key. They're what accepting it joins, or what it would join if it's one of the suggestions.
  def pairs_of(key) = chosen.fetch(key, [])

  # The key of the kind of transfer that two payments would be, going by their movements' ids. Nil if they can't be the same money, or have been
  # sorted or kept apart. It doesn't need to have happened a few times, as suggestions do when money changes currency.
  def kind_of(leaving_id, arriving_id)
    leaving, arriving = [leaving_id, arriving_id].map { |id| payments.find { |payment| payment.movement_id == id } }
    return unless leaving && arriving && leaving.account_id != arriving.account_id
    return if leaving.kept_apart_from.include?(arriving.id) || !could_be_pair?(leaving, arriving)

    Pair.new(leaving:, arriving:).key
  end

  # Joins every pair like the ones the owner has accepted. Gives how many there were.
  def join
    rules.select(&:accepted).sum { |rule| chosen.fetch(rule.key, []).count { |pair| join_pair(pair, rule) } }
  end

  # Payments that look like one end of an accepted transfer, without the other end. The latest come first. It leaves out ones
  # that a rule says are to or from an account that Tuppence can't see, ones whose other end was in an account that's closed
  # now, as nothing more arrives there, and ones that fit a pair the owner has said isn't a transfer.
  def one_sided
    open = @user.accounts.money.active.ids.to_set
    accepted = rules.select { |rule| rule.accepted && open.include?(rule.from_account_id) && open.include?(rule.to_account_id) }
    # The menu needs this on every page.
    return [] if accepted.empty?

    ends = accepted.flat_map { |rule| [[rule.from_account_id, rule.leaving_words, true], [rule.to_account_id, rule.arriving_words, false]] }.to_set
    found = (@payments || read(rows.where(account_id: ends.map(&:first).uniq)))
      .select { |payment| payment.kept_apart_from.empty? && ends.include?([payment.account_id, payment.words, payment.money.negative?]) }
    unseen = Entry.where(account: @user.accounts.unseen, movement_id: found.map(&:movement_id)).pluck(:movement_id)
    without_refused(found.reject { |payment| unseen.include?(payment.movement_id) }).sort_by { |payment| [payment.date, payment.movement_id] }.reverse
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
  # Kinds the owner hasn't answered for choose too, so that accepting one joins exactly what it was shown with.
  def chosen
    @chosen ||= begin
      used = Set.new
      possible.merge(possible_exchanges).except(*rules.reject(&:accepted).map(&:key))
        .sort_by { |key, pairs| [-(without_sharing(pairs).size + joined_already.fetch(key, 0)), pairs.first.exchange? ? 1 : 0, pairs.map(&:order).min, key] }
        .each_with_object({}) do |(key, pairs), found|
          some = without_sharing(pairs, used)
          next unless worth_choosing?(key, some)

          used.merge(some.flat_map { |pair| [pair.leaving.movement_id, pair.arriving.movement_id] })
          found[key] = some
        end
    end
  end

  # A similar price isn't as good a sign as the same amount. So it takes a few, not counting any that the owner's rules have
  # found a category for, such as pay and a regular bill.
  def worth_choosing?(key, pairs)
    return pairs.any? if pairs.none?(&:exchange?) || accepted_rules.key?(key)

    pairs.count { |pair| !sorted?(pair.leaving) && !sorted?(pair.arriving) } >= ENOUGH_EXCHANGES
  end

  def without_sharing(...) = self.class.without_sharing(...)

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
      }.sort_by(&:order).group_by(&:key)
    end
  end

  # The same for money that changed currency, leaving out any that don't fit with the others of their kind.
  def possible_exchanges
    out, into = payments.partition { |payment| payment.money.negative? }
    into = into.group_by(&:date)
    pairs = out.flat_map do |leaving|
      ((leaving.date + EXCHANGE_EARLIEST)..(leaving.date + LATEST)).flat_map { |date| into.fetch(date, []) }
        .select { |arriving| arriving.money.currency != leaving.money.currency && !leaving.kept_apart_from.include?(arriving.id) }
        .map { |arriving| Pair.new(leaving:, arriving:) }.select { |pair| pair.price.possible? }
    end
    known_until = BankTransaction.where(account: @user.accounts.money).group(:account_id).maximum(:date)
    pairs.group_by(&:key).to_h { |key, some| [key, ExchangePattern.new(some, joined: latest_joined(key), known_until:).fitting] }.compact_blank
  end

  def latest_joined(key)
    rule = accepted_rules[key]
    return [] unless rule

    rule.movements.where(kind: "transfer").newest_first.limit(LATEST_JOINED).includes(:bank_transactions, entries: :account).filter_map do |movement|
      left, arrived = [movement.leaving, movement.arriving].map { |entry| movement.bank_transactions.find { |row| row.account_id == entry.account_id }&.date }
      ExchangePattern::Joined.new(price: ExchangePrice.new(movement.leaving.money, movement.arriving.money), days: (arrived - left).to_i) if left && arrived
    end
  end

  # Takes out payments that could be a pair with another, of a kind that the owner said to leave as money out and money in. The
  # other may have a category by now, so it isn't always one of `payments`.
  def without_refused(found)
    refused = rules.reject(&:accepted)
    return found if found.empty? || refused.empty?

    dates = found.map(&:date).minmax
    others = nil
    found.reject do |payment|
      out = payment.money.negative?
      ends = refused.select { |rule| (out ? [rule.from_account_id, rule.leaving_words] : [rule.to_account_id, rule.arriving_words]) == [payment.account_id, payment.words] }
        .map { |rule| out ? [rule.to_account_id, rule.arriving_words] : [rule.from_account_id, rule.leaving_words] }
      next false if ends.empty?

      others ||= read(all_rows.where(account_id: refused.flat_map { |rule| [rule.from_account_id, rule.to_account_id] }.uniq, date: (dates.first - LATEST)..(dates.last + LATEST))
        .merge(Movement.where.not(kind: "transfer"))).group_by { |other| [other.account_id, other.words] }
      others.values_at(*ends).compact.flatten.any? { |other| out ? could_be_pair?(payment, other) : could_be_pair?(other, payment) }
    end
  end

  def could_be_pair?(leaving, arriving)
    return false unless leaving.money.negative? && arriving.money.positive?

    days = (arriving.date - leaving.date).to_i
    return (EARLIEST..LATEST).cover?(days) && leaving.money.abs == arriving.money if leaving.money.currency == arriving.money.currency

    (EXCHANGE_EARLIEST..LATEST).cover?(days) && ExchangePrice.new(leaving.money, arriving.money).possible?
  end

  # What the bank sent that the owner hasn't sorted, though a rule may have, and that's still the same amount.
  def payments = @payments ||= read(rows)

  def rows
    all_rows.where(account: @user.accounts.money.active)
      .where("entries.account_id = bank_transactions.account_id AND entries.minor_units = bank_transactions.minor_units").merge(@among)
  end

  def all_rows = BankTransaction.where(account: @user.accounts.money).joins(movement: :entries).order(:id)

  def read(rows)
    # The menu needs this on every page, and there can be thousands, so it only reads the columns that matter.
    rows.pluck(:id, :movement_id, :account_id, :date, :details, :kept_apart_from).uniq(&:first).filter_map do |id, movement_id, account_id, date, details, kept_apart_from|
      payment = BankPayment.new(details, currencies.fetch(account_id))
      Payment.new(id:, movement_id:, account_id:, date:, money: payment.money, words: payment.kind_of_words, name: payment.description, kept_apart_from:) unless payment.shop?
    end.uniq(&:movement_id)
  end

  def currencies = @currencies ||= @user.accounts.money.pluck(:id, :currency).to_h

  # The movements that one of the owner's rules has put in a category, among those that Tuppence may still join up.
  def sorted?(payment)
    @sorted ||= Entry.where(account: @user.accounts.categories).pluck(:movement_id).to_set
    @sorted.include?(payment.movement_id)
  end
end
