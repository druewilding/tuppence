# What it takes to have enough for something by a certain day, such as a holiday in July: how much to put aside now and on each
# payday before then, and which accounts could manage it. It only works things out, and never saves anything.
class BucketSaving
  LONGEST = 10.years

  # `spare` is what the plan leaves, or nil if the account isn't in it. `free` is what's there now and isn't in a bucket. Both are before anything
  # is put aside.
  Place = Data.define(:account, :spare, :free, :each) do
    def spare_after = spare && spare - each

    def enough_now? = [spare, free].compact.all? { |money| !(money - each).negative? }
  end

  # `saved` is what there is for it already.
  def initialize(user, cost:, by:, saved: nil)
    @user = user
    @cost = cost
    @by = by
    @saved = saved || cost.with(minor_units: 0)
  end

  attr_reader :cost, :by

  def still_to_save = cost.with(minor_units: [cost.minor_units - @saved.minor_units, 0].max)

  # Whether the first amount can go in today. If not, that's for the plan that's made next, which puts the monthly amount in by itself.
  def starts_now? = !plan.nil? && !plan.last_day?

  # The ones after today, and before it's needed.
  def paydays
    @paydays ||= begin
      first = starts_now? ? plan.ends_on : RegularPayments.next_payday(@user)
      [first, *RegularPayments.paydays(@user, from: first + 10, to: @by - 1)].select { |day| day < @by }
    end
  end

  # Today counts as one.
  def times = paydays.size + 1

  # Rounded up to something that's easier to plan with, so the last time may need less.
  def each
    one = 10**Money::DECIMAL_PLACES.fetch(cost.currency)
    cost.with(minor_units: still_to_save.minor_units.ceildiv(times * one) * one)
  end

  # The open accounts with its currency. The ones with enough come first, and then the ones with the most to spare.
  def places
    @places ||= begin
      money = BucketMoney.new(@user)
      planned = plan&.ordered_accounts.to_a
      @user.accounts.money.active.where(currency: cost.currency).order(:name)
        .map { |account| Place.new(account:, spare: (plan.left(account) if planned.include?(account)), free: money.free(account), each:) }
        .sort_by { |place| [place.enough_now? ? 0 : 1, -(place.spare || place.free).minor_units] }
    end
  end

  def plan = @plan ||= @user.current_plan
end
