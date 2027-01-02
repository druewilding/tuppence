# The bills that are easy to forget: those that come every quarter or year, for the year to come. Every plan has the weekly and monthly
# ones already.
#
# When they're due and what they cost comes from the ones before, so it's only ever about right.
class BillsAhead
  # How many of each there are in a year, for the ones that count as easy to forget.
  PER_YEAR = {"quarter" => 4, "year" => 1}.freeze
  # How many days before one is due the home page mentions it. It's long enough to have a payday in it, to put something aside.
  SOON = 42
  # How many the home page mentions at once, and how big they have to be: this much of the biggest one in the same currency.
  MOST_SOON = 3
  BIG = 0.1
  # How many days ahead to look for something that was only paid once, and how many of those to show in each currency.
  MAYBE_AHEAD = 90
  MOST_MAYBES = 5
  # How many days there have to be since the time before, for something to have been paid only once a year.
  ALONE = 300

  # How many days from when it's due something can be paid, or planned, and still be for it. It's less if it comes more often.
  NEAR = 42

  # `money` is what to expect. If it varies, that's the most it has cost lately, or what it was at the same time the year before if it goes
  # with the seasons (`year_before`). That and `last` are RegularPayments::Payments. It doesn't have a `rhythm` if it was only paid once.
  Bill = Data.define(:due_on, :money, :rhythm, :last, :year_before) do
    def initialize(year_before: nil, **) = super

    delegate :name, :called, :category, :account, :key, to: :last
    delegate :currency, to: :money

    def sure? = !rhythm.nil?

    # It should have been here by now, but it can still be on its way.
    def late?(today = Date.current) = due_on < today

    # One of its payments, for a link to its shop.
    def movement_id = last.movement_ids.last
  end

  # A calendar month with the bills that are due in it, which can be none.
  Month = Data.define(:start, :bills, :money)

  # What it takes to have enough for a year of them in time: this much every month, if there's `to_start_with` already.
  Saving = Data.define(:per_month, :to_start_with)

  # `history` is a RegularPayments for the owner's open accounts, if there's one already. `app` is the AI app that's asking, if one is.
  def initialize(user, app: nil, history: nil, today: Date.current)
    @user = user
    @app = app
    @today = today
    @history = history || RegularPayments.new(user, user.accounts.money.active, today:)
  end

  # Everything that's expected, with the first to come first. Each has as many as there are in a year, so they add up to what a year costs.
  # If the first has been paid some other way, they start with the one after.
  def all
    @all ||= in_order(regulars.select { |regular| PER_YEAR.key?(regular.rhythm.name) }.flat_map do |regular|
      count = PER_YEAR.fetch(regular.rhythm.name)
      bills = regular.next_ones(count + 1).map { |day| Bill.new(due_on: day, money: regular.money_on(day), rhythm: regular.rhythm, last: regular.latest, year_before: regular.year_before(day)) }
      paid?(bills.first) ? bills.drop(1) : bills.first(count)
    end)
  end

  # Payments from about a year ago that may be yearly, as nothing like them was paid before or since. Most of what's only paid once isn't a
  # bill, so they have to be in a category that has regular bills in it.
  def maybes
    @maybes ||= in_order(once.group_by { |payment| payment.money.currency }.values.flat_map { |some| some.max_by(MOST_MAYBES) { |payment| payment.money.minor_units } }
      .map { |payment| Bill.new(due_on: payment.date >> 12, money: payment.money, rhythm: nil, last: payment) })
  end

  def any? = all.any? || maybes.any?

  # The main currency comes first.
  def currencies = [*all, *maybes].map(&:currency).uniq.sort_by { |currency| @user.currency_order(currency) }

  # What a whole year of them costs in one currency.
  def per_year(currency) = all.select { |bill| bill.currency == currency }.sum(Money.new(minor_units: 0, currency:), &:money)

  # The same amount goes in with every new plan, rounded up to something that's easier to plan with. What's due before there's enough of
  # those has to be there from the start. Something due on a payday may be paid before the money is put aside.
  def saving(currency)
    bills = all.select { |bill| bill.currency == currency }
    return if bills.empty?

    one = 10**Money::DECIMAL_PLACES.fetch(currency)
    each = per_year(currency).minor_units.ceildiv(12 * one) * one
    days = BucketSaving.new(@user, cost: per_year(currency), by: bills.last.due_on).paydays
    paid = 0
    short = bills.map { |bill| (paid += bill.money.minor_units) - each * days.count { |day| day < bill.due_on } }
    Saving.new(per_month: Money.new(minor_units: each, currency:), to_start_with: Money.new(minor_units: [0, *short].max.ceildiv(one) * one, currency:))
  end

  # What the app that's asking may call one, or nil if that's hidden from it. `name` is only for the owner.
  def shown_name(bill) = shown[bill.movement_id]

  # Each month for a year, or until the last one is due. It starts with this month, or earlier if one is late. Maybes don't count.
  def months(currency)
    bills = all.select { |bill| bill.currency == currency }
    due = bills.map { |bill| bill.due_on.beginning_of_month }
    first = [@today.beginning_of_month, *due].min
    last = [first >> 11, *due].max
    Enumerator.produce(first) { |start| start >> 1 }.take_while { |start| start <= last }.map do |start|
      some = bills.select { |bill| start.all_month.cover?(bill.due_on) }
      Month.new(start:, bills: some, money: some.sum(Money.new(minor_units: 0, currency:), &:money))
    end
  end

  # The big ones that are due before long, and that the owner hasn't planned for.
  def soon
    @soon ||= in_order(all.select { |bill| bill.due_on.between?(@today, @today + SOON) && big?(bill) && !planned?(bill) }
      .max_by(MOST_SOON) { |bill| ExchangePrice.rough_worth(bill.money) })
  end

  private

  def in_order(bills) = bills.sort_by { |bill| [bill.due_on, bill.name] }

  def regulars = @regulars ||= @history.all.select { |regular| regular.to_account.nil? && regular.category&.kind == "spending" }

  def once
    days = (@today << 12)..((@today + MAYBE_AHEAD) << 12)
    known = regulars.to_set { |regular| [regular.account.id, regular.key] }
    with_bills = regulars.select { |regular| regular.rhythm.months }.map(&:category).reject(&:uncategorised?).to_set
    @history.payments.group_by { |payment| [payment.account.id, payment.key] }.except(*known).values.filter_map do |some|
      *before, last = RegularPayments.by_day(some)
      last if days.cover?(last.date) && last.to_account.nil? && with_bills.include?(last.category) && before.none? { |payment| payment.date > last.date - ALONE } && !paid_since?(last)
    end
  end

  # Whether something like it has been paid since, which can be from another account or with other words from the bank.
  def paid_since?(last) = @history.payments.any? { |payment| payment.date > last.date && MissedBills.same_payment?(payment.called, payment.money, last) }

  # Whether a regular one has been paid from another account, with other words from the bank, or as something the owner was expecting. What's
  # regular itself is another bill.
  def paid?(bill)
    @history.payments.any? { |payment| payment.date > bill.last.date && near?(payment.date, bill) && !regular_ids.include?(payment.movement_ids.first) && MissedBills.same_payment?(payment.called, payment.money, bill) } ||
      expected.any? { |some| !some.waiting? && expected_for?(some, bill) }
  end

  def regular_ids = @regular_ids ||= regulars.flat_map(&:movement_ids).to_set

  def near?(day, bill) = (day - bill.due_on).abs <= [NEAR, bill.rhythm.days.first / 2].min

  def big?(bill)
    biggest = all.select { |other| other.currency == bill.currency }.map { |other| other.money.minor_units }.max
    bill.money.minor_units >= biggest * BIG
  end

  # Whether the plan they're using has it, or they've told Tuppence about it.
  def planned?(bill) = lines.any? { |line| line_for?(line, bill) } || expected.any? { |some| some.waiting? && expected_for?(some, bill) }

  # Something they added themselves only has its name and amount to go by. They may be putting the money aside instead.
  def line_for?(line, bill)
    return false if line.account_id != bill.account.id || (line.due_on && !near?(line.due_on, bill))
    return bill.last.planned_as?(line.key, line.money, costs: bill.money) if line.key && line.kind != "savings"

    %w[each whole].include?(line.way) && MissedBills.same_name?(line.name, bill.called) && MissedBills.fits?(line.money, bill.money)
  end

  def expected_for?(some, bill)
    some.paid_on > bill.last.date && near?(some.paid_on, bill) && MissedBills.same_name?(some.name, name_for(some.made_by, bill)) && MissedBills.fits?(some.money, bill.money)
  end

  # What to compare with a name that an app gave something (`by_app`), or that the owner did. An app that's asking could otherwise find out
  # words that are hidden from it, by adding something with a guess in its name and seeing whether the bill goes away. The owner's own name
  # for it only counts if that app may see those.
  def name_for(by_app, bill) = (@app && by_app) ? PaymentName.for_app(@app, shown_name(bill), bill.called) : bill.called

  def shown = @shown ||= PayeeSummary.new(@user, days: (@today - RegularPayments::HISTORY).., show_names: @app.sees_names?).names

  def lines = @lines ||= @user.current_plan&.lines.to_a

  def expected = @expected ||= @user.expected_payments.where(removed_at: nil).includes(:account).to_a
end
