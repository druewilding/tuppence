# Works out how much of a plan has happened, from the payments that have come in since it was made. Nothing's saved, so
# sorting, joining or deleting a payment puts it right.
#
# Each payment counts once, for the first of these that wants it: a regular payment or transfer it belongs to, something
# the owner added with its name in it, something they ticked off themselves, its category, and savings. Any other spending
# comes off what was kept for the unexpected.
#
# An expected payment counts as if its payment were already here, so nothing changes when it arrives. As its money is still in the
# account, Plan#left takes it off the balance.
class PlanProgress
  # A payment can be from this many days before the plan and still be new, as banks take a while.
  EARLIEST = 7
  # What a payment can be compared to what was planned, and still be the same thing.
  FITS = 0.5..1.5
  # The same for one that would otherwise come off something else, so that it needs to be more certain.
  ALMOST = 0.95..1.05

  # How much of a transfer is as good as all of it, as the price can change a little before money is sent abroad.
  ENOUGH = 0.9

  # `money` is what left the account, so it's negative if it arrived. `other` is the owner's account at the other end. `keys`
  # are what a line for it could have. It has an `expected` instead of a `movement` if it hasn't arrived. `sent_before` is whether it left the other account before the plan was made.
  Payment = Data.define(:account_id, :date, :money, :name, :keys, :movement, :other, :sent_before, :expected) do
    def initialize(expected: nil, **) = super

    def category_id = expected ? expected.category_id : movement.category&.id

    def refund? = !!movement&.refund?

    def for?(key) = keys.any?(key)
  end

  # How far one line has come. `planned` is for each time, and `extra` is what came off it without being its own payment.
  # `enough` is how much of a transfer or savings finishes it.
  Done = Data.define(:way, :planned, :times, :payments, :ticked, :extra, :enough) do
    # How much of it has been used.
    def used = payments.sum(extra, &:money)

    # What the plan still needs to keep for it.
    def still
      nothing = planned.with(minor_units: 0)
      return nothing if ticked

      case way
      when "each" then planned.with(minor_units: planned.minor_units * [times - payments.size, 0].max)
      when "whole" then enough? ? nothing : rest
      else rest
      end
    end

    # Whether payments have finished it, without the owner saying so. There can always be more everyday spending.
    def seen? = way != "pot" && payments.any? && with(ticked: false).still.zero?

    def finished? = ticked || seen?

    # What's left of an amount to spend from, whether or not the owner has ticked it off.
    def unspent = with(ticked: false).still

    def over = planned.with(minor_units: used.positive? ? [used.minor_units - planned.minor_units, 0].max : 0)

    private

    def enough? = !planned.zero? && used.minor_units.fdiv(planned.minor_units) >= enough

    def rest
      left = planned.minor_units - used.minor_units
      planned.with(minor_units: planned.negative? ? left.clamp(planned.minor_units, 0) : left.clamp(0, planned.minor_units))
    end
  end

  # Whether a payment could be for a line, by its key or its name, and its amount.
  def self.for_line?(line, money, name, keys)
    FITS.cover?(money.minor_units.fdiv(line.minor_units)) && ((line.key && keys.include?(line.key)) || named_in?(line.name, name))
  end

  def self.named_in?(name, payment_name)
    words, others = [name, payment_name].map { |text| text.downcase.scan(/[[:alnum:]]+/) }
    words.any? { |word| word.size > 2 } && (words - others).empty?
  end

  delegate :named_in?, to: :class, private: true

  def initialize(plan)
    @plan = plan
    @lines = plan.saved_lines
    @claimed = Hash.new { |claimed, line| claimed[line] = [] }
    @arrived = Hash.new { |arrived, line| arrived[line] = [] }
    @waiting = [*payments, *expected]
    match
  end

  # What left the line's own account.
  def leaving(line)
    extra = case line.kind
    when "unexpected" then overspent(line.account_id, line.money)
    when "bucket" then line.bucket ? @plan.bucket_shortage(line) : nothing(line.money)
    else nothing(line.money)
    end
    Done.new(way: line.way, planned: line.money, times: line.times, payments: @claimed[line], ticked: line.paid, extra:, enough: enough(line))
  end

  # What reached the other account.
  def arriving(line)
    planned = line.arriving_money
    Done.new(way: line.way, planned:, times: line.times, payments: @arrived[line].map { |payment| payment.with(money: -payment.money) }, ticked: line.arrived, extra: nothing(planned), enough: enough(line))
  end

  # Whether something like this, for about as much, has been paid since the plan was made.
  def paid?(account_id, key, money) = payments.any? { |payment| payment.account_id == account_id && payment.for?(key) && FITS.cover?(payment.money.minor_units.fdiv(money.minor_units)) }

  # Whether a line from an earlier plan has been paid since that one's last day, or is expected to be.
  def paid_since?(line, day)
    [*payments.select { |payment| payment.date > day }, *@plan.expected_payments.map { |expected| from_expected(expected) }].any? do |payment|
      payment.account_id == line.account_id && self.class.for_line?(line, payment.money, payment.name, payment.keys)
    end
  end

  # The payments that count as new in this account, whether or not a line wanted them.
  def movement_ids(account) = payments.select { |payment| payment.movement && payment.account_id == account.id }.map { |payment| payment.movement.id }

  # Spending from this account that no line wanted, which is only possible if nothing's kept for the unexpected.
  def unplanned(account)
    @waiting.select { |payment| payment.account_id == account.id && spending?(payment) && !kept_back_before?(payment) }.sum(Money.new(minor_units: 0, currency: account.currency), &:money)
  end

  private

  def enough(line) = line.changes_currency? ? ENOUGH : 1

  def nothing(money) = money.with(minor_units: 0)

  def match
    own = @lines.select { |line| line.way != "pot" && line.kind != "savings" }
    keyed, named = own.partition(&:key)
    claim_closest(keyed) { |line, payment| payment.for?(line.key) }
    # Someone may send it a bit at a time.
    keyed.select { |line| line.way == "whole" }.each { |line| claim(line) { |payment| payment.for?(line.key) && same_way?(payment.money, line.money) } }
    claim_arrivals
    # An expected payment for a regular payment only has its name to go by.
    claim_closest(keyed) { |line, payment| payment.expected && named?(line, payment) }
    claim_closest(named) { |line, payment| named?(line, payment) }
    # Its payment may have come in under any name, and mustn't come off something else as well.
    ticked = own.select(&:paid)
    claim_closest(ticked.select { |line| @claimed[line].empty? }, sizes: ALMOST) { |_, payment| !expected?(payment, keyed) }
    claim_closest(ticked.select { |line| @claimed[line].empty? }) { |_, payment| !expected?(payment, keyed) && !in_a_pot?(payment) }

    [*of_kind("category"), *of_kind("savings")].each { |line| claim(line) { |payment| for_pot?(line, payment) && !kept_back_before?(payment) } }
    of_kind("unexpected").each { |line| claim(line) { |payment| spending?(payment) && !kept_back_before?(payment) } }
  end

  # Something from before the plan that the owner had already said they'd spent. Its money was kept back when the plan was made, so
  # it belongs to the last one, and mustn't use up what this one has for everyday spending or the unexpected. It's the same once
  # its payment arrives.
  def kept_back_before?(payment)
    return before_this_plan?(payment.expected) if payment.expected

    @kept_back ||= @plan.user.expected_payments.arrived.where(account: @plan.accounts, paid_on: ...@plan.starts_on).select { |expected| before_this_plan?(expected) }.to_set(&:movement_id)
    @kept_back.include?(payment.movement.id)
  end

  def before_this_plan?(expected) = expected.paid_on < @plan.starts_on && expected.created_at <= @plan.created_at

  def spending?(payment) = payment.money.positive? || payment.refund?

  def of_kind(kind) = @lines.select { |line| line.kind == kind }

  # Whether it belongs to one of these lines, even if that has had all of its payments.
  def expected?(payment, lines) = lines.any? { |line| line.account_id == payment.account_id && payment.for?(line.key) }

  def in_a_pot?(payment) = [*of_kind("category"), *of_kind("savings")].any? { |line| line.account_id == payment.account_id && for_pot?(line, payment) }

  def for_pot?(line, payment)
    return payment.other&.kind == "savings" if line.kind == "savings"

    !line.category_id.nil? && payment.category_id == line.category_id
  end

  def same_way?(money, other) = (money.minor_units * other.minor_units).positive?

  # Money that was already on its way isn't what the plan is for, unless the owner says that it had left.
  def new_enough?(line, payment) = !payment.sent_before || line.paid

  def claim(line)
    taken, @waiting = @waiting.partition { |payment| payment.account_id == line.account_id && new_enough?(line, payment) && yield(payment) }
    @claimed[line].concat(taken)
  end

  # Gives each line as many payments as it's for, with the amounts that are closest first.
  def claim_closest(lines, sizes: FITS, &)
    @waiting -= closest(lines, ->(line) { [line.account_id, line.money] }, @claimed, sizes:, &)
  end

  # `about` gives the account and amount to look for.
  def closest(lines, about, claimed, sizes: FITS)
    pairs = lines.flat_map do |line|
      account_id, planned = about.call(line)
      next [] if planned.zero?

      @waiting.select { |payment| payment.account_id == account_id && new_enough?(line, payment) && yield(line, payment) }
        .map { |payment| [line, payment, payment.money.minor_units.fdiv(planned.minor_units)] }
        .select { |_, _, size| sizes.cover?(size) }
    end
    taken = Set.new
    pairs.sort_by.with_index { |(_, payment, size), index| [(size - 1).abs, payment.date, index] }.each do |line, payment, _|
      next if taken.include?(payment) || claimed[line].size >= line.times

      claimed[line] << payment
      taken << payment
    end
    claimed.each_value { |some| some.sort_by!(&:date) }
    taken.to_a
  end

  # Money that arrived from another account in the plan, for each line that sends it.
  def claim_arrivals
    lines = @lines.select(&:to_account)
    from = ->(line, payment) { payment.for?("to:#{line.account_id}") && same_way?(payment.money, -line.arriving_money) }
    @waiting -= closest(lines, ->(line) { [line.to_account_id, -line.arriving_money] }, @arrived, &from)
    lines.select { |line| line.way == "whole" }.each do |line|
      rest, @waiting = @waiting.partition { |payment| payment.account_id == line.to_account_id && new_enough?(line, payment) && from.call(line, payment) }
      @arrived[line].concat(rest)
    end
  end

  # Everyday spending that went over what was planned for it.
  def overspent(account_id, money)
    of_kind("category").select { |line| line.account_id == account_id }.map { |line| leaving(line).over }.sum(nothing(money), &:itself)
  end

  # Whether a payment has the line's name in it, as far as whoever added the line may know. An app could otherwise find out who the owner
  # paid, or an account number, by adding lines and seeing which are ticked off.
  def named?(line, payment)
    return named_in?(line.name, payment.name) unless line.plan_change

    name = HiddenNumbers.hide(line.name)
    # Finding out which names an app may see takes years of payments, so it's only for a name that would fit.
    could_be_named?(name, payment) && named_in?(name, HiddenNumbers.hide(name_for_app(line.plan_change.connected_app, payment)))
  end

  # Whether the line has one of the names that an app could see for this payment.
  def could_be_named?(name, payment)
    return true unless payment.movement

    [payment.name, PayeeSummary.shown_name(payment.movement.description, payment.movement.bank_transactions.first&.payment)].any? { |shown| named_in?(name, HiddenNumbers.hide(shown)) }
  end

  # `app` is nil if it's been disconnected. It gets no more than any other app then, as it may be back.
  def name_for_app(app, payment)
    return (app&.expects_payments? ? payment.name : "") if payment.expected
    # A transfer is called after the owner's own account, which every app may see.
    return payment.name if app&.sees_names? || payment.movement.kind == "transfer"

    @shown_to_anyone ||= PayeeSummary.new(@plan.user, days: (@plan.starts_on - EARLIEST)..).names
    @shown_to_anyone[payment.movement.id].to_s
  end

  # Everything that changed a balance after the plan was made.
  def payments
    @payments ||= Entry.joins(:movement)
      .where(account: @plan.accounts, movements: {user_id: @plan.user_id, kind: %w[spending income transfer], date: (@plan.starts_on - EARLIEST)..@plan.ends_on_in_database})
      .includes(:account, movement: [{bank_transactions: :account}, {entries: :account}])
      .filter_map { |entry| describe(entry) }.sort_by { |payment| [payment.date, payment.movement.id] }
  end

  # The same days count as for real payments, or a line would change when one arrives.
  def expected
    @plan.expected_payments.select { |expected| expected.paid_on >= [@plan.starts_on - EARLIEST, started_on(expected.account_id)].max }.map { |expected| from_expected(expected) }
  end

  def from_expected(expected) = Payment.new(account_id: expected.account_id, date: expected.paid_on, money: expected.money, name: expected.name, keys: [], movement: nil, other: nil, sent_before: false, expected:)

  def describe(entry)
    movement = entry.movement
    row = movement.bank_transactions.find { |some| some.account_id == entry.account_id }
    # A transfer that was joined up is as old as its first half, but this may be the other one.
    came_at = movement.joined? ? (row || movement).created_at : [movement, row].compact.map(&:created_at).min
    date = row&.date || movement.date
    return if came_at <= @plan.created_at
    return if date < started_on(entry.account_id) && !from_the_plan?(movement, entry)

    other = movement.money_entries.find { |some| some.account_id != entry.account_id }&.account || expected_other(entry, row)
    name = movement.description
    name = "#{entry.money.negative? ? "To" : "From"} #{other.name}" if movement.kind == "transfer"
    Payment.new(account_id: entry.account_id, date:, money: -entry.money, name:, movement:, other:,
      keys: [("to:#{other.id}" if other), RegularPayments.words(movement.description, row&.payment)].compact, sent_before: sent_before?(movement, entry))
  end

  # A file with older payments moves the start of its account back and leaves its balance alone, so those aren't new.
  def started_on(account_id) = (@started_on ||= @plan.plan_accounts.to_h { |some| [some.account_id, some.account_opened_on] })[account_id] || Account::EARLIEST

  # Money from another account in the plan. If it counts as sent there, it has to count as arrived here.
  def from_the_plan?(movement, entry) = movement.kind == "transfer" && entry.money.positive? && @plan.account_ids.include?(movement.leaving.account_id)

  def sent_before?(movement, entry)
    return false unless movement.joined? && entry.money.positive?

    left = movement.bank_transactions.find { |row| row.account_id == movement.leaving.account_id }
    (left || movement).created_at <= @plan.created_at
  end

  # Where money went or came from when only one side of a transfer has arrived, if it's like others the owner has accepted. If
  # that could be several accounts, it's anyone's guess.
  def expected_other(entry, row)
    return if row.nil? || row.minor_units != entry.minor_units

    words = row.payment.kind_of_words
    accounts = if entry.money.negative?
      transfer_rules.select { |rule| rule.from_account_id == entry.account_id && rule.leaving_words == words }.map(&:to_account)
    else
      transfer_rules.select { |rule| rule.to_account_id == entry.account_id && rule.arriving_words == words }.map(&:from_account)
    end
    accounts.uniq.then { |some| some.first if some.one? && Movement.not_sorted_by_owner(@plan.user).exists?(entry.movement_id) }
  end

  def transfer_rules = @transfer_rules ||= @plan.user.transfer_rules.accepted.includes(:from_account, :to_account).to_a
end
