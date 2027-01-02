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
  # are what a line for it could have, and `own` is what the owner calls it, if that's not what the bank does. It has an `expected` instead of a `movement` if it hasn't arrived. `told` is
  # the ExpectedPayment the owner told Tuppence about, before and after it arrives, so that it belongs to the same line all along. `sent_before` is whether it left the other account before the plan was made.
  Payment = Data.define(:account_id, :date, :money, :name, :keys, :movement, :other, :sent_before, :expected, :told, :own) do
    def initialize(expected: nil, told: expected, own: nil, **) = super

    def category_id = expected ? expected.category_id : movement.category&.id

    def refund? = !!movement&.refund?

    def for?(key) = keys.any?(key)

    # Whether the owner's name for it is what a line with this key is for.
    def named_for?(key) = !own.nil? && own.downcase == key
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

  # Whether a payment has every word of a name in its own.
  def self.named_in?(name, payment_name)
    words, others = [name, payment_name].map { |text| text.downcase.scan(/[[:alnum:]]+/) }
    words.any? { |word| word.size > 2 } && (words - others).empty?
  end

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
  def paid?(account_id, key, name, money)
    payments.any? { |payment| payment.account_id == account_id && ((for_key?(key, name, money, payment) && costs?(payment, money, FITS)) || (not_named_yet?(key, name, payment) && costs?(payment, money, ALMOST))) }
  end

  # Every payment that this has looked at, by the ids of its movement and its expected payment.
  def looked_at = @looked_at ||= [*payments, *expected].flat_map { |payment| ids(payment) }.to_set

  # What a line in an earlier plan still needs, now that there's this one: how many times, if it's paid a number of times, and
  # otherwise how much. What was paid after that plan's last day counts too, apart from what this plan has a line of its own for.
  # It also gives how much of that would come off a new line here, as the line has to be that much bigger.
  def still_needed(line, earlier)
    done = earlier.progress.leaving(line)
    return [0, 0] if done.still.zero?

    paid = since(earlier).select { |payment| payment.account_id == line.account_id && for_line?(line, payment) }
    paid.select! { |payment| FITS.cover?(payment.money.minor_units.fdiv(line.minor_units)) } if line.way == "each"
    here = paid.select { |payment| looked_at.intersect?(ids(payment)) && new_enough?(line, payment) }
    return [[done.times - done.payments.size - paid.size, 0].max, here.size] if line.way == "each"

    left = [done.still.minor_units - paid.sum { |payment| payment.money.minor_units }, 0].max
    [(left <= line.minor_units * (1 - done.enough)) ? 0 : left, here.sum { |payment| payment.money.minor_units }]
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
    # What the owner calls it says more than what the bank does, which can be the same for several lines.
    claim_closest(keyed) { |line, payment| payment.named_for?(line.key) }
    claim_closest(keyed) { |line, payment| has_key?(line, payment) }
    # Someone may send it a bit at a time.
    keyed.select { |line| line.way == "whole" }.each { |line| claim(line) { |payment| has_key?(line, payment) && same_way?(payment.money, line.money) } }
    claim_arrivals
    # An expected payment for a regular payment only has its name to go by, and its bank may call it something else when it arrives.
    claim_closest(keyed) { |line, payment| told_as?(line, payment) }
    claim_closest(named) { |line, payment| named?(line, payment) }
    # One that the owner has named in the past doesn't have that name yet when it comes, and the bank says the same about other things.
    claim_closest(keyed, sizes: ALMOST) { |line, payment| not_named_yet?(line.key, line.name, payment) }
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
    told = payment.told
    !told.nil? && told.paid_on < @plan.starts_on && told.created_at <= @plan.created_at
  end

  # Payments after an earlier plan's last day that it knows nothing about, whether or not they were here before this plan was made.
  # Anything this plan has a line of its own for isn't for that one.
  def since(earlier)
    (@since ||= {})[earlier.id] ||= begin
      waiting = @plan.expected_payments.map { |expected| from_expected(expected) }
      known = earlier.progress.looked_at
      own = @lines.select { |line| line.way != "pot" && line.kind != "savings" }.flat_map { |line| @claimed[line] + @arrived[line] }.flat_map { |payment| ids(payment) }.to_set
      [*describe_all(movements.where(date: (earlier.ends_on + 1)..@plan.ends_on_in_database)), *waiting].reject { |payment| ids(payment).any? { |id| known.include?(id) || own.include?(id) } }
    end
  end

  def ids(payment) = [([:movement, payment.movement.id] if payment.movement), ([:told, payment.told.id] if payment.told)].compact

  def for_line?(line, payment)
    return false unless same_way?(payment.money, line.money)

    (line.key && has_key?(line, payment)) || told_as?(line, payment) || named_in?(line.name, payment.name) || (not_named_yet?(line.key, line.name, payment) && costs?(payment, line.money, ALMOST))
  end

  def spending?(payment) = payment.money.positive? || payment.refund?

  def of_kind(kind) = @lines.select { |line| line.kind == kind }

  # Whether it belongs to one of these lines, even if that has had all of its payments.
  def expected?(payment, lines) = lines.any? { |line| line.account_id == payment.account_id && has_key?(line, payment) }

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
    return true if told_as?(line, payment)
    return false if payment.expected
    return named_in?(line.name, payment.name) unless line.plan_change

    name = HiddenNumbers.hide(line.name)
    # Finding out which names an app may see takes years of payments, so it's only for a name that would fit.
    could_be_named?(name, payment) && named_in?(name, HiddenNumbers.hide(name_for_app(line.plan_change.connected_app, payment)))
  end

  def has_key?(line, payment) = for_key?(line.key, line.name, line.money, payment)

  # Whether a payment has the key of something with this name and money. The bank may say the same about other things, so if the owner has
  # called the payment something else than that, it has to cost almost the same.
  def for_key?(key, name, money, payment)
    return false unless payment.for?(key)
    return true if payment.own.nil? || key.start_with?("to:") || payment.named_for?(key)

    PaymentName.from_owner?(payment.own.downcase, name) || named_in?(payment.own, name) || costs?(payment, money, ALMOST)
  end

  # Whether it's what the bank always says about something that has this key and name because of what the owner calls it.
  def not_named_yet?(key, name, payment)
    said = payment.movement&.bank_name
    wanted = PaymentName.bank_part(key, name) if said && payment.movement.own_name.nil?
    !wanted.nil? && PaymentName.same_kind?(said, wanted)
  end

  def costs?(payment, money, sizes) = !money.zero? && sizes.cover?(payment.money.minor_units.fdiv(money.minor_units))

  # Whether the owner told Tuppence about it with the line's name in it. An app's line only gets those if the app may see them.
  def told_as?(line, payment)
    return false unless payment.told
    return named_in?(line.name, payment.told.name) unless line.plan_change

    !!line.plan_change.connected_app&.expects_payments? && named_in?(HiddenNumbers.hide(line.name), HiddenNumbers.hide(payment.told.name))
  end

  # Whether the line has one of the names that an app could see for this payment.
  def could_be_named?(name, payment)
    [payment.name, PayeeSummary.shown_name(payment.movement.description, payment.movement.bank_transactions.first&.payment)].any? { |shown| named_in?(name, HiddenNumbers.hide(shown)) }
  end

  # `app` is nil if it's been disconnected. It gets no more than any other app then, as it may be back.
  def name_for_app(app, payment)
    # A transfer is called after the owner's own account, which every app may see.
    return payment.name if payment.movement.kind == "transfer"
    # The owner's own name for it needs another permission.
    return app.sees_own_names? ? payment.name : payment.movement.bank_name || payment.name if app&.sees_names?

    @shown_to_anyone ||= PayeeSummary.new(@plan.user, days: (@plan.starts_on - EARLIEST)..).names
    @shown_to_anyone[payment.movement.id].to_s
  end

  def named_in?(...) = PlanProgress.named_in?(...)

  # Everything that changed a balance after the plan was made. What the owner said they'd paid during it belongs here, even if the
  # bank gives it a day after payday.
  def payments
    @payments ||= begin
      days = (@plan.starts_on - EARLIEST)..@plan.ends_on_in_database
      told = @plan.user.expected_payments.arrived.where(account: @plan.accounts, paid_on: days)
      describe_all(movements.where(date: days).or(movements.where(id: told.select(:movement_id))), only_new: true)
    end
  end

  def movements = Movement.where(user_id: @plan.user_id, kind: %w[spending income transfer])

  def describe_all(movements, only_new: false)
    entries = Entry.where(account: @plan.accounts, movement: movements).includes(:account, movement: [{bank_transactions: :account}, {entries: :account}]).to_a
    entries.select! { |entry| new?(entry) } if only_new
    told = @plan.user.expected_payments.arrived.where(movement_id: entries.map(&:movement_id)).index_by(&:movement_id)
    entries.map { |entry| describe(entry, told[entry.movement_id]) }.sort_by { |payment| [payment.date, payment.movement.id] }
  end

  # The same days count as for real payments, or a line would change when one arrives.
  def expected
    @plan.expected_payments.select { |expected| expected.paid_on >= [@plan.starts_on - EARLIEST, started_on(expected.account_id)].max }.map { |expected| from_expected(expected) }
  end

  def from_expected(expected) = Payment.new(account_id: expected.account_id, date: expected.paid_on, money: expected.money, name: expected.name, keys: [], movement: nil, other: nil, sent_before: false, expected:)

  # What the bank said about this half of a movement.
  def row_for(entry) = entry.movement.bank_transactions.find { |some| some.account_id == entry.account_id }

  def new?(entry)
    movement, row = entry.movement, row_for(entry)
    # A transfer that was joined up is as old as its first half, but this may be the other one.
    came_at = movement.joined? ? (row || movement).created_at : [movement, row].compact.map(&:created_at).min
    came_at > @plan.created_at && ((row&.date || movement.date) >= started_on(entry.account_id) || from_the_plan?(movement, entry))
  end

  def describe(entry, told)
    movement, row = entry.movement, row_for(entry)
    other = movement.money_entries.find { |some| some.account_id != entry.account_id }&.account || expected_other(entry, row)
    name = movement.name
    name = "#{entry.money.negative? ? "To" : "From"} #{other.name}" if movement.kind == "transfer"
    Payment.new(account_id: entry.account_id, date: row&.date || movement.date, money: -entry.money, name:, movement:, other:, told:, own: movement.own_name,
      keys: [("to:#{other.id}" if other), RegularPayments.words(movement.description, row&.payment), movement.own_name&.downcase].compact, sent_before: sent_before?(movement, entry))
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
