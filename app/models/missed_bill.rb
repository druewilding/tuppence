# A regular payment that should have been here by now, such as a phone bill whose direct debit didn't go through. The owner may also have
# stopped it, so this only says that it hasn't come.
#
# It would rather say nothing than be wrong, as a bank can be slow and a habit isn't a bill. It's only said for about two weeks, as after
# that RegularPayments takes it that the payment has stopped.
class MissedBill
  # How many of the latest gaps have to fit its rhythm.
  STEADY = 3
  # How many of something weekly have to cost exactly the same, as otherwise it could be a shop the owner often goes to.
  SAME = 5

  # `due_on` is about when it should have come.
  attr_reader :regular, :due_on

  # The ones that have been due the longest come first. `plan` is the owner's current one, if there is one, as it keeps track of its own payments.
  def self.all(user, plan: nil)
    accounts = user.accounts.money.active.includes(:bank_account, :file_imports).to_a
    history = RegularPayments.new(user, accounts)
    found = history.all.select { |regular| regular.to_account.nil? && regular.category&.kind == "spending" && steady?(regular) }
    found.reject { |regular| in_plan?(regular, plan) || paid_since?(regular, history) }
      .select { |regular| late?(regular, known_until(regular.account, accounts, history)) }
      .map { |regular| new(regular) }.sort_by { |missed| [missed.due_on, missed.name] }
  end

  # Whether it has kept to its rhythm lately.
  def self.steady?(regular)
    gaps = regular.payments.last(STEADY + 1).each_cons(2).map { |before, after| (after.date - before.date).to_i }
    gaps.all? { |gap| regular.rhythm.days.cover?(gap) } && (regular.rhythm.months || regular.payments.last(SAME).map(&:money).uniq.one?)
  end
  private_class_method :steady?

  # Later than it has any reason to be, going by what Tuppence knew on that day.
  def self.late?(regular, known_until)
    known_until > regular.next_due + regular.late_after && known_until - regular.latest.date > regular.rhythm.days.last
  end
  private_class_method :late?

  # The last day that Tuppence knows about in an account. If the owner adds its payments by hand, they've got as far as the latest one.
  def self.known_until(account, accounts, history)
    accounts.find { |some| some.id == account.id }.checked_on || history.payments.rfind { |payment| payment.account.id == account.id }.date
  end
  private_class_method :known_until

  # The plan already says so if something paid once is late, and the owner may have ticked it off.
  def self.in_plan?(regular, plan)
    plan&.saved_lines&.any? { |line| line.account_id == regular.account.id && line.regular_key == regular.key && (line.times == 1 || line.paid) }
  end
  private_class_method :in_plan?

  # Whether it has come from another account, or for another price that hasn't been paid often enough to be regular.
  def self.paid_since?(regular, history)
    history.payments.any? do |payment|
      payment.key == regular.key && payment.date > regular.latest.date && payment.money.currency == regular.money.currency &&
        PlanProgress::FITS.cover?(payment.money.minor_units.fdiv(regular.money.minor_units))
    end
  end
  private_class_method :paid_since?

  def initialize(regular)
    @regular = regular
    @due_on = regular.next_due
  end

  delegate :name, :category, :rhythm, to: :regular

  # What it cost the last time, and when.
  def money = regular.latest.money

  def last_on = regular.latest.date

  # One of its payments, for a link to its shop.
  def movement_id = regular.latest.movement_ids.last
end
