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

  # `money` is what to expect, which is the most it has cost lately if it varies, and `last` is the RegularPayments::Payment it goes by.
  # It doesn't have a `rhythm` if it was only paid once.
  Bill = Data.define(:due_on, :money, :rhythm, :last) do
    delegate :name, :category, :account, :key, to: :last
    delegate :currency, to: :money

    def sure? = !rhythm.nil?

    # It should have been here by now, but it can still be on its way.
    def late?(today = Date.current) = due_on < today

    # One of its payments, for a link to its shop.
    def movement_id = last.movement_ids.last
  end

  # A calendar month with the bills that are due in it, which can be none.
  Month = Data.define(:start, :bills, :money)

  # `history` is a RegularPayments for the owner's open accounts, if there's one already.
  def initialize(user, history: nil, today: Date.current)
    @user = user
    @today = today
    @history = history || RegularPayments.new(user, user.accounts.money.active, today:)
  end

  # Everything that's expected, with the first to come first. Each has as many as there are in a year, so they add up to what a year costs.
  def all
    @all ||= in_order(regulars.select { |regular| PER_YEAR.key?(regular.rhythm.name) }.flat_map do |regular|
      regular.next_ones(PER_YEAR.fetch(regular.rhythm.name)).map { |day| Bill.new(due_on: day, money: regular.money, rhythm: regular.rhythm, last: regular.latest) }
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

  # Each month from now on, for a year or until the last one is due. It starts earlier if one is late. Maybes don't count.
  def months(currency)
    bills = all.select { |bill| bill.currency == currency }
    this_month = @today.beginning_of_month
    first, last = [this_month, this_month >> 11, *bills.map { |bill| bill.due_on.beginning_of_month }].minmax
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
      *before, last = some
      last if days.cover?(last.date) && last.to_account.nil? && with_bills.include?(last.category) && before.none? { |payment| payment.date > last.date - ALONE }
    end
  end

  def big?(bill)
    biggest = all.select { |other| other.currency == bill.currency }.map { |other| other.money.minor_units }.max
    bill.money.minor_units >= biggest * BIG
  end

  # Whether the plan they're using has it, or they've told Tuppence about it. Something they added themselves only has its name to go by.
  def planned?(bill)
    lines.any? { |line| line.account_id == bill.account.id && (line.key ? line.key == bill.key : line.way == "each" && MissedBills.same_name?(line.name, bill.name)) } ||
      expected.any? { |some| MissedBills.same_name?(some.name, bill.name) }
  end

  def lines = @lines ||= @user.current_plan&.lines.to_a

  def expected = @expected ||= @user.expected_payments.waiting.to_a
end
