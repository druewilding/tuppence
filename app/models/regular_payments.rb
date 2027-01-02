# Finds what the owner pays, or is paid, again and again: the same words at a steady rhythm, such as a phone bill each month
# or car insurance each year. It works out when the next ones are due from the ones before. It only ever suggests.
class RegularPayments
  # Long enough to see something yearly twice.
  HISTORY = 800
  # How many days late one can be before it's no longer on its way. A weekly one that's later than that was skipped.
  LATE = 7
  LATE_IN_WEEK = 3
  # How many days from the last working day of a month still counts as the end of it, for bank holidays.
  MONTH_END = 1
  # How many of the latest ones say what the next will cost.
  LATEST = 3

  # `days` is how far apart they can be, and `least` how many it takes to be sure.
  Rhythm = Data.define(:name, :days, :months, :least)
  RHYTHMS = [
    Rhythm.new(name: "week", days: 5..9, months: nil, least: 5),
    Rhythm.new(name: "month", days: 23..38, months: 1, least: 3),
    Rhythm.new(name: "quarter", days: 76..107, months: 3, least: 3),
    Rhythm.new(name: "year", days: 345..385, months: 12, least: 2)
  ].freeze
  # How many of the latest ones have to fit, as habits and prices change.
  RECENT = 12
  # How many of the gaps between them have to fit, as some can be missing.
  MOST = 0.6
  # How many it takes to pick out the ones of the same amount from others with the same words.
  SAME_AMOUNT = 5
  # How many quarterly ones need one from the year before, to tell whether it goes with the seasons.
  ENOUGH_YEARS = 2
  # From this many on, it can cost something different each time, such as electricity.
  MANY = 6

  # `called` is a PaymentName, and `key` is what it has in common with others of its kind. `bank_key` is the same without the owner's names.
  Payment = Data.define(:key, :date, :money, :called, :account, :to_account, :category, :movement_ids, :bank_key) do
    def initialize(key:, bank_key: key, **) = super

    def name = called.to_s

    # Whether something in a plan with this key and amount is for payments like this. If the owner has named them since, it still has the
    # bank's words for a key. The bank says those about other things too, so then it has to cost almost the same.
    def planned_as?(other_key, amount, costs: money)
      other_key == key || (other_key == bank_key && amount.currency == costs.currency && PlanProgress::ALMOST.cover?(amount.minor_units.fdiv(costs.minor_units)))
    end
  end

  # One regular payment, with the latest times it was paid. Its key tells it from the others in its account. `movement_ids`
  # has the earlier ones too.
  Regular = Data.define(:payments, :rhythm, :movement_ids) do
    def latest = payments.last

    delegate :key, :name, :called, :account, :to_account, :category, to: :latest

    # What it cost last time. If it varies, it's the most that it has cost lately, to be on the safe side.
    def money
      # It's paid several times before payday, so one that had something extra in it shouldn't count each time.
      return payments.last(SAME_AMOUNT).map(&:money).tally.max_by(&:last).first unless rhythm.months

      amounts = payments.last(LATEST).map(&:money)
      most, least = amounts.max_by(&:minor_units), amounts.min_by(&:minor_units)
      (most.minor_units <= least.minor_units * 1.05) ? latest.money : most
    end

    # What to expect on a day when it's due.
    def money_on(day) = year_before(day)&.money || money

    # The payment from the same time the year before, or the year before that, if it goes with the seasons. Some quarterly bills have
    # something extra in them at the same time each year.
    def year_before(day)
      return unless seasonal?

      [12, 24].lazy.filter_map { |months| near(day << months) }.first
    end

    # The days it's due after the latest one, up to the last day given.
    def due(until_day, today: Date.current)
      Enumerator.produce(1) { |count| count + 1 }.lazy.map { |count| nth_after_latest(count) }
        .take_while { |date| date <= until_day }.reject { |date| date < today - late_after }.to_a
    end

    # The days of this many after the latest one, even if the first has been.
    def next_ones(count) = (1..count).map { |number| nth_after_latest(number) }

    # When the one after the latest is due, even if that day has been.
    def next_due = nth_after_latest(1)

    # How many days after that it can still be on its way.
    def late_after = rhythm.months ? LATE : LATE_IN_WEEK

    def going?(today) = today - latest.date <= rhythm.days.last + LATE * 2

    private

    def near(day) = payments.find { |payment| (payment.date - day).abs <= rhythm.days.first / 2 }

    # Whether what it costs is a lot closer to the year before than to the one before. A new price is the other way round.
    def seasonal?
      return false unless rhythm.name == "quarter"

      years = payments.filter_map { |payment| [near(payment.date << 12), payment].then { |pair| pair if pair.all? } }
      years.size >= ENOUGH_YEARS && apart(years) * 2 < apart(payments.each_cons(2).to_a)
    end

    def apart(pairs) = pairs.sum { |before, after| (after.money.minor_units - before.money.minor_units).abs }.fdiv(pairs.size)

    def nth_after_latest(count)
      return first_week + 7 * (count - 1) unless rhythm.months

      date = latest.date >> (rhythm.months * count)
      return date unless at_month_end?

      # If it's always the same day of the month, that may be all there is to it. The earlier one is safer.
      last = RegularPayments.last_working_day(date)
      payments.last(LATEST).map { |payment| payment.date.day }.uniq.one? ? [date, last].min : last
    end

    # On its usual day of the week, even if the last one was moved by a bank holiday.
    def first_week
      usual = payments.last(5).map { |payment| payment.date.wday }.tally.max_by(&:last).first
      (latest.date + 4..).find { |date| date.wday == usual }
    end

    def at_month_end? = payments.last(LATEST).count { |payment| (RegularPayments.last_working_day(payment.date) - payment.date).abs <= MONTH_END } >= 2
  end

  # Not counting bank holidays, which differ from country to country.
  def self.last_working_day(date) = date.end_of_month.downto(date.beginning_of_month).find(&:on_weekday?)

  # The next day that the owner's biggest regular income is due, or the end of a month if there isn't any. It's at least a
  # few days away, as someone who plans just before payday means the one after.
  def self.next_payday(user, today: Date.current, at_least: 10)
    from = today + at_least
    monthly_pay(user, today)&.due(from + 62, today:)&.find { |date| date >= from } || [today, today >> 1].map { |date| last_working_day(date) }.find { |date| date >= from }
  end

  # Every one of those days from one day to another, as far as anyone can tell.
  def self.paydays(user, from:, to:, today: Date.current)
    return [] if to < from

    pay = monthly_pay(user, today)
    days = pay ? pay.due(to, today:) : (0..((to.year - from.year) * 12 + to.month - from.month)).map { |months| last_working_day(from.beginning_of_month >> months) }
    days.select { |day| day.between?(from, to) }
  end

  def self.monthly_pay(user, today)
    new(user, user.accounts.money.active, coming_in: true, today:).all.select { |regular| regular.rhythm.name == "month" }.max_by { |regular| ExchangePrice.rough_worth(regular.money) }
  end
  private_class_method :monthly_pay

  # What payments of the same kind have in common, from what the bank said if it said anything.
  def self.words(description, bank_payment) = bank_payment&.kind_of_words || description.downcase

  # Several on one day count as one, such as two amounts moved to savings. They have to be in order.
  def self.by_day(payments)
    payments.chunk_while { |before, after| before.date == after.date }.map do |some|
      some.last.with(money: some.map(&:money).reduce(:+), movement_ids: some.flat_map(&:movement_ids))
    end
  end

  # `except` is the ids of movements to leave out.
  def initialize(user, accounts, coming_in: false, today: Date.current, except: [])
    @user, @accounts, @coming_in, @today, @except = user, accounts, coming_in, today, except
  end

  def all = @all ||= payments.group_by { |payment| kind_of(payment) }.values.flat_map { |some| find_in(some) }

  # Everything that was paid, whether or not it's regular, with the earliest first.
  def payments
    @payments ||= with_own_keys(entries.pluck(:movement_id, :account_id, :minor_units, :currency).filter_map { |entry| describe(*entry) }
      .sort_by { |payment| [payment.date, payment.movement_ids] })
  end

  private

  # A bank can say the same about all sorts of things, such as anything paid through PayPal. So the ones that the owner has named the same
  # belong together, along with any that the bank calls that, unless what the bank says has a rhythm already.
  def with_own_keys(payments)
    named = payments.select { |payment| payment.called.own }
    return payments if named.empty?

    alike = payments.group_by { |payment| kind_of(payment) }
    found = named.map { |payment| kind_of(payment) }.uniq.flat_map { |kind| find_in(alike.fetch(kind)) }
    moving = named.group_by { |payment| [payment.account.id, payment.called.own_key] }.flat_map do |kind, some|
      rhythm = regular((some + alike.fetch(kind, [])).uniq.sort_by { |payment| [payment.date, payment.movement_ids] })&.rhythm
      some.reject { |payment| found.any? { |regular| regular.movement_ids.intersect?(payment.movement_ids) && (steady?(regular.payments) || [nil, regular.rhythm].include?(rhythm)) } }
    end.to_set
    payments.map { |payment| moving.include?(payment) ? payment.with(key: payment.called.own_key) : payment }
  end

  def kind_of(payment) = [payment.account.id, payment.key]

  def kinds = @coming_in ? "income" : %w[spending transfer]

  # There can be years of these and the home page needs them, so only the columns that matter are read. Loading each movement
  # with its entries, accounts and bank transactions takes several times as long.
  def entries
    @entries ||= Entry.joins(:movement).where(account: @accounts, movements: {user_id: @user.id, kind: kinds, date: (@today - HISTORY)..@today})
      .where(minor_units: @coming_in ? 1.. : ...0).where.not(movement_id: @except)
  end

  def describe(movement_id, account_id, minor_units, currency)
    date, kind, description = movements.fetch(movement_id)
    account = places.fetch(account_id)
    sides = all_sides.fetch(movement_id)
    to = sides.filter_map { |id, amount| places.fetch(id) if amount.positive? }.find(&:money?) if kind == "transfer"
    # Its price differs each time, so the owner decides how much to send.
    return if to && to.currency != currency

    details = bank_details[[movement_id, account_id]]
    bank_payment = BankPayment.new(details, account.currency) if details
    key = to ? "to:#{to.id}" : RegularPayments.words(description, bank_payment)
    Payment.new(key:, date:, money: Money.new(minor_units: minor_units.abs, currency:), called: to ? PaymentName.new(bank: "To #{to.name}") : PaymentName.of(description, bank_payment),
      account:, to_account: to, category: sides.map { |id, _| places.fetch(id) }.find(&:sorted_into?), movement_ids: [movement_id])
  end

  # Every account there is, with the ledger's own, by its id.
  def places = @places ||= Account.where(user: @user).index_by(&:id)

  def movements
    @movements ||= Movement.where(id: entries.select(:movement_id)).pluck(:id, :date, :kind, :description).to_h { |id, *rest| [id, rest] }
  end

  # The accounts and amounts of all the entries that each movement has.
  def all_sides
    @all_sides ||= Entry.where(movement_id: entries.select(:movement_id)).order(:id).pluck(:movement_id, :account_id, :minor_units)
      .group_by(&:first).transform_values { |rows| rows.map { |_, *side| side } }
  end

  # What the bank said, by movement and account. If there are several, it's the first.
  def bank_details
    @bank_details ||= BankTransaction.where(movement_id: entries.select(:movement_id), account: @accounts).order(id: :desc)
      .pluck(:movement_id, :account_id, :details).to_h { |id, account_id, details| [[id, account_id], details] }
  end

  # Something extra now and then, such as more pocket money in the middle of a week, hides the rhythm. So if there isn't one,
  # this looks at each amount by itself.
  def find_in(payments)
    whole = regular(payments)
    return [whole] if whole

    payments.group_by(&:money).values.select { |some| some.size >= SAME_AMOUNT }.filter_map { |some| regular(some) }
  end

  def regular(all_payments)
    payments = RegularPayments.by_day(all_payments).last(RECENT)
    gaps = payments.map(&:date).each_cons(2).map { |before, after| (after - before).to_i }
    rhythm = RHYTHMS.find { |some| payments.size >= some.least && gaps.count { |gap| some.days.cover?(gap) } >= gaps.size * MOST }
    return unless rhythm
    return if !steady?(payments) && (payments.size < MANY || rhythm.months.nil?)

    Regular.new(payments: [*payments[...-1], with_its_name(payments.last, all_payments)], rhythm:, movement_ids: all_payments.flat_map(&:movement_ids)).then { |found| found if found.going?(@today) }
  end

  # A new one has no name from the owner yet, so it's called what they've called the others, if that's always the same. The bank may say the
  # same about other things, so one name among many isn't enough, unless it's for the one just before and that cost almost the same.
  def with_its_name(latest, payments)
    before = payments.reject { |payment| payment.movement_ids.intersect?(latest.movement_ids) }
    own = before.filter_map { |payment| payment.called.own }
    return latest if latest.called.own || own.uniq(&:downcase).size != 1 || latest.called.bank.casecmp?(own.first)

    just_before = before.last.called.own && PlanProgress::ALMOST.cover?(latest.money.minor_units.fdiv(before.last.money.minor_units))
    return latest unless just_before || own.size * 2 > before.size

    latest.with(called: latest.called.with(own: own.last))
  end

  # Whether at least half of them cost about the same, or both if there are only two.
  def steady?(payments)
    amounts = payments.map { |payment| payment.money.minor_units }.sort
    middle = amounts[amounts.size / 2]
    amounts.count { |amount| (amount - middle).abs <= middle * 0.25 } >= [2, amounts.size / 2.0].max
  end
end
