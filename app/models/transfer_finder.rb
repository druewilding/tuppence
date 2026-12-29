# Finds payments that are really the owner moving money between their own accounts: the same amount, out of one and into
# another, a few days apart. Many things cost the same, so it only suggests them. Once the owner has accepted a kind of
# transfer, as a TransferRule, it joins the ones like it.
#
# It leaves alone anything the owner has sorted or changed themselves, and payments to shops.
class TransferFinder
  # Money that leaves on a Friday usually arrives on the Monday, and later when there are bank holidays.
  LATEST = 7
  # Some banks work at weekends, so it can arrive before the other bank writes down that it left.
  EARLIEST = -3

  Payment = Data.define(:movement_id, :account_id, :date, :money, :words, :name)

  Pair = Data.define(:leaving, :arriving) do
    def days = (arriving.date - leaving.date).to_i

    def key = [leaving.account_id, arriving.account_id, leaving.words, arriving.words]

    # The surest first: the closest days, with money that arrived before it left at the end.
    def order = [days.negative? ? 1 : 0, days.abs, leaving.date, leaving.movement_id, arriving.movement_id]
  end

  # Pairs with the same accounts and words, which the owner can answer for all at once.
  Suggestion = Data.define(:key, :pairs) do
    def smallest = amounts.min_by(&:minor_units)

    def largest = amounts.max_by(&:minor_units)

    def latest = pairs.sort_by { |pair| pair.leaving.date }.reverse

    private

    def amounts = pairs.map { |pair| pair.leaving.money.abs }
  end

  def initialize(user)
    @user = user
  end

  # Kinds of transfer that the owner hasn't said anything about yet. The most frequent go first, so that a payment that
  # happens to be the same amount one week can't take the place of a regular one.
  def suggestions
    used = Set.new
    possible.except(*rules.map(&:key))
      .sort_by { |key, pairs| [-closest(pairs, Set.new).size, pairs.map(&:order).min, key] }
      .filter_map { |key, pairs| closest(pairs, used).presence&.then { |found| Suggestion.new(key:, pairs: found) } }
      .sort_by { |suggestion| [-suggestion.pairs.size, suggestion.key] }
  end

  # Joins every pair like the ones the owner has accepted. Gives how many there were.
  def join
    used = Set.new
    rules.select(&:accepted).sum do |rule|
      closest(possible.fetch(rule.key, []), used).count do |pair|
        leaving, arriving = [pair.leaving, pair.arriving].map { |payment| @user.movements.find_by(id: payment.movement_id) }
        leaving && arriving && leaving.join(arriving, rule:)
      end
    end
  end

  # Payments that look like one end of an accepted transfer, without the other end. The latest come first.
  def one_sided
    accepted = rules.select(&:accepted)
    leaving = accepted.map { |rule| [rule.from_account_id, rule.leaving_words] }.to_set
    arriving = accepted.map { |rule| [rule.to_account_id, rule.arriving_words] }.to_set
    payments.select { |payment| (payment.money.negative? ? leaving : arriving).include?([payment.account_id, payment.words]) }
      .sort_by { |payment| [payment.date, payment.movement_id] }.reverse
  end

  private

  def rules = @rules ||= @user.transfer_rules.order(:id).to_a

  # Every two payments that could be the same money, by their accounts and words. A payment can be in several.
  def possible
    @possible ||= begin
      out, into = payments.partition { |payment| payment.money.negative? }
      into = into.group_by { |payment| payment.money.abs }
      out.flat_map { |leaving|
        into.fetch(leaving.money.abs, [])
          .select { |arriving| arriving.account_id != leaving.account_id && (EARLIEST..LATEST).cover?((arriving.date - leaving.date).to_i) }
          .map { |arriving| Pair.new(leaving:, arriving:) }
      }.group_by(&:key)
    end
  end

  # Picks pairs so that no payment is in two of them.
  def closest(pairs, used)
    pairs.sort_by(&:order).select do |pair|
      ids = [pair.leaving.movement_id, pair.arriving.movement_id]
      used.merge(ids) if ids.none? { |id| used.include?(id) }
    end
  end

  # What the bank sent that's still just as it arrived: uncategorised, and the same amount.
  def payments
    @payments ||= BankTransaction.where(kept_apart: false, account: @user.accounts.money.active)
      .joins(movement: :entries).where("entries.account_id = bank_transactions.account_id AND entries.minor_units = bank_transactions.minor_units")
      .merge(Movement.uncategorised(@user)).includes(:account).order(:id)
      .reject { |row| row.payment.shop? }
      .map { |row| Payment.new(movement_id: row.movement_id, account_id: row.account_id, date: row.date, money: row.payment.money, words: row.payment.kind_of_words, name: row.payment.description) }
      .uniq(&:movement_id)
  end
end
