# Finds regular payments that should have been here by now, such as a phone bill whose direct debit didn't go through. The owner may also
# have stopped one, so this only says that it hasn't come.
#
# It would rather say nothing than be wrong, as a bank can be slow, a file may not have those days, and a habit isn't a bill. Each is only
# there for about two weeks, as after that RegularPayments takes it that the payment has stopped.
class MissedBills
  # How many of the latest gaps have to fit its rhythm.
  STEADY = 3
  # How many of something weekly have to cost exactly the same, as otherwise it could be a shop the owner often goes to.
  SAME = 5
  # What a company's name can end with, and what banks add to it. One bank may say it and another not.
  EXTRAS = %w[as aps ltd limited plc gmbh llc inc dd].freeze

  # `due_on` is about when it should have come, `money` and `last_on` are from the last time, and `movement_id` is for a link to its shop.
  Missed = Data.define(:regular) do
    delegate :name, :called, :category, :rhythm, to: :regular

    def due_on = regular.next_due

    def money = regular.latest.money

    def last_on = regular.latest.date

    def movement_id = regular.latest.movement_ids.last
  end

  # Whether they could be called the same. Either can be a PaymentName, which has the owner's name for it too.
  def self.same_name?(one, other) = PaymentName.wrap(one).same?(PaymentName.wrap(other))

  # Whether either has all of the other one's words.
  def self.same_words?(one, other)
    one, other = [one, other].map { |name| name.downcase.gsub("a/s", "as").scan(/[[:alnum:]]+/).then { |words| (words - EXTRAS).presence || words }.join(" ") }
    PlanProgress.named_in?(one, other) || PlanProgress.named_in?(other, one)
  end

  # Whether an amount could be for something that usually costs the other. In different currencies they can't be compared, so then the name
  # has to do.
  def self.fits?(money, usual) = money.currency != usual.currency || PlanProgress::FITS.cover?(money.minor_units.fdiv(usual.minor_units))

  # Whether a payment could be for this bill, which is anything with a name, a key and money. If the bill was only found by the owner's name
  # for it, the bank says the same about other things, so then one that they haven't named has to cost almost the same.
  def self.same_payment?(called, money, bill)
    return false unless fits?(money, bill.money)

    same = same_name?(called, bill.called)
    return same if called.own || !PaymentName.from_owner?(bill.key, bill.name) || same_words?(called.bank, bill.called.own)
    return false unless same || PaymentName.same_kind?(called.bank, bill.called.bank)

    money.currency == bill.money.currency && PlanProgress::ALMOST.cover?(money.minor_units.fdiv(bill.money.minor_units))
  end

  # The home page already says what's late in the plan the owner is using, so those are left out. They're there for an app, if it's the one
  # that's asking, as nothing else tells it.
  # `history` is a RegularPayments for the owner's open accounts, if there's one already.
  def initialize(user, app: nil, history: nil)
    @user = user
    @app = app
    @history = history
  end

  # The ones that have been due the longest come first.
  def all
    @all ||= late.reject { |regular| in_a_plan?(regular) || expected?(regular) || paid_since?(regular) || may_be_missing?(regular) }
      .map { |regular| Missed.new(regular:) }.sort_by { |missed| [missed.due_on, missed.name] }
  end

  private

  def accounts = @accounts ||= @user.accounts.money.active.includes(:bank_account, :file_imports).index_by(&:id)

  def history = @history ||= RegularPayments.new(@user, accounts.values)

  def late = @late ||= history.all.select { |regular| bill?(regular) && late?(regular) }

  # Whether it's spending that has kept to its rhythm lately.
  def bill?(regular)
    return false unless regular.to_account.nil? && regular.category&.kind == "spending"

    gaps = regular.payments.last(STEADY + 1).each_cons(2).map { |before, after| (after.date - before.date).to_i }
    gaps.all? { |gap| regular.rhythm.days.cover?(gap) } && (regular.rhythm.months || regular.payments.last(SAME).map(&:money).uniq.one?)
  end

  # Later than it has any reason to be, going by the last day that Tuppence knows about.
  def late?(regular)
    known = known_until(regular.account.id)
    known > regular.next_due + regular.late_after && known - regular.latest.date > regular.rhythm.days.last
  end

  # A file may have been downloaded long before it was brought in, so it's only known to go up to its last payment. If the owner adds
  # payments by hand, they've got as far as the latest one.
  def known_until(account_id)
    account = accounts.fetch(account_id)
    account.bank_account&.last_fetched_at&.to_date || FileImport.newest(account.file_imports.select(&:imported?))&.last_on ||
      history.payments.rfind { |payment| payment.account.id == account_id }.date
  end

  # Whether the owner has ticked it off, or the plan they're using keeps track of it.
  def in_a_plan?(regular)
    plans.any? do |plan|
      plan.lines.any? { |line| for_this?(line, regular) && (line.paid ? covers?(plan, line, regular) : plan == current_plan && tracked?(line, regular)) }
    end
  end

  # Whether the plan says itself once it's late (Overview#late). An app only hears about it from then on, unless the plan has seen it paid.
  def tracked?(line, regular)
    return false unless line.times == 1 && line.due_on && near?(line, regular)

    @app.nil? || line.due_on > Date.current - Overview::LATE_AFTER || seen_paid?(line)
  end

  # Without what an app has said is paid, as it could be guessing what the line is called.
  def seen_paid?(line)
    done = current_plan.progress.leaving(line)
    done.with(payments: done.payments.reject { |payment| payment.told&.made_by }).finished?
  end

  def current_plan = @current_plan ||= @user.current_plan

  # Every plan that could have had any of these in it.
  def plans = @plans ||= @user.plans.where(ends_on: (Date.current - RegularPayments::RHYTHMS.last.days.last)..).includes(:lines).to_a

  # One that the owner added themselves only has its name to go by, as in PlanProgress.
  def for_this?(line, regular)
    return false unless line.account_id == regular.account.id

    line.key ? regular.latest.planned_as?(line.key, line.money) : line.way == "each" && same_name?(line.name, name_for(line.plan_change, regular))
  end

  # Whether a line that's ticked off was for the one that hasn't come, rather than the one after.
  def covers?(plan, line, regular)
    return false unless (plan.starts_on - regular.late_after..plan.ends_on).cover?(regular.next_due)

    line.times > 1 || line.due_on.nil? || near?(line, regular)
  end

  def near?(line, regular) = (line.due_on - regular.next_due).abs <= regular.rhythm.days.first / 2

  # Whether the owner has told Tuppence that they've paid it, or are about to. It may have arrived since under another name.
  def expected?(regular)
    @expected ||= @user.expected_payments.where(removed_at: nil).includes(:account).to_a
    @expected.any? { |expected| expected.paid_on > regular.latest.date && same_name?(expected.name, name_for(expected.made_by, regular)) && fits?(expected.money, regular) }
  end

  # What to compare with a name that an app gave something (`by_app`), or that the owner did. An app that's asking could otherwise find out
  # words that are hidden from it, by adding something with a guess in its name and seeing whether the missed payment goes away. The owner's
  # own name for it only counts if that app may see those.
  def name_for(by_app, regular)
    return regular.called unless @app && by_app

    @shown ||= PayeeSummary.new(@user, days: late.map { |some| some.latest.date }.min.., show_names: @app.sees_names?).names
    PaymentName.for_app(@app, @shown[regular.latest.movement_ids.last], regular.called)
  end

  # Whether it has come from another account, or at another price that hasn't been paid often enough to be regular. Another bank may call
  # it something else, and it can have been joined into a transfer.
  def paid_since?(regular)
    left.any? do |entry|
      next false unless entry.movement.date > regular.latest.date && fits?(entry.money.abs, regular)

      description = entry.movement.description
      bank_payment = entry.movement.bank_transactions.find { |row| row.account_id == entry.account_id }&.payment
      RegularPayments.words(description, bank_payment) == regular.key || names(entry.movement, bank_payment).any? { |called| MissedBills.same_payment?(called, entry.money.abs, regular.latest) }
    end
  end

  # A transfer has one name for both of its halves, and "Transfer" isn't the owner's name for this one.
  def names(movement, bank_payment)
    return [PaymentName.of(movement.description, bank_payment)] unless movement.kind == "transfer"

    [bank_payment&.description, movement.description].compact.without(Movement::DEFAULT_TRANSFER).map { |name| PaymentName.wrap(name) }
  end

  # Everything that has left the owner's accounts since the first of these was last paid.
  def left
    @left ||= begin
      movements = @user.movements.where(kind: %w[spending transfer], date: (late.map { |regular| regular.latest.date }.min + 1)..)
      Entry.where(movement: movements, account: @user.accounts.money, minor_units: ...0).includes(movement: {bank_transactions: :account}).to_a
    end
  end

  # Whether it could have come on a day that Tuppence has no payments for.
  def may_be_missing?(regular)
    days = (regular.next_due - regular.late_after)..(regular.next_due + regular.late_after)
    gaps(accounts.fetch(regular.account.id)).any? { |from, to| from <= days.last && to >= days.first }
  end

  def gaps(account)
    bank = account.bank_account
    (@gaps ||= {})[account.id] ||= [*MissingPayments.new(account).gaps.map { |gap| [gap.after, gap.before] }, *([[bank.missing_from, bank.missing_until]] if bank&.missing_payments?)]
  end

  def fits?(money, regular) = MissedBills.fits?(money, regular.latest.money)

  def same_name?(one, other) = MissedBills.same_name?(one, other)
end
