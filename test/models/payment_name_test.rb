require "test_helper"

# What the bank calls something, and what the owner does.
class PaymentNameTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    @account = add_account("Here", opened_on: Date.new(2024, 12, 1))
  end

  test "the owner's name is in brackets, after the bank's" do
    bring_in ["Online Payment", "-90", PAYDAY]
    payment = Movement.sole
    assert_equal ["Online Payment", "Online Payment", nil], [payment.name, payment.bank_name, payment.own_name]

    call payment, "Example Cloud"
    assert_equal ["Online Payment (Example Cloud)", "Online Payment", "Example Cloud"], [payment.name, payment.bank_name, payment.own_name]
    assert_equal "Example Cloud", MovementForm.for(payment).description
    # Only another way to write the same.
    call payment, "ONLINE payment"
    assert_equal "ONLINE payment", payment.name

    # Without a name of its own, it's the bank's again.
    call payment, ""
    assert_equal ["Online Payment", nil], [payment.name, payment.own_name]
    assert_nil MovementForm.for(payment).description
  end

  test "something the owner added has the one name, and can't do without it" do
    tea = add_movement("spending", "5", account: @account, description: "Tea")
    assert_equal ["Tea", nil, nil], [tea.name, tea.own_name, tea.bank_name]
    assert_not form(tea, "").save
  end

  test "names are alike if either one is, unless the owner has named both" do
    cloud, films = ["Example Cloud", "Example Films"].map { |own| PaymentName.new(bank: "ONLINE PAYMENT", own:) }
    assert cloud.same?(PaymentName.wrap("Online Payment"))
    assert cloud.same?(PaymentName.wrap("Example Cloud Ltd"))
    assert_not cloud.same?(films)
    assert_not cloud.same?(PaymentName.wrap("Example Films"))
  end

  test "payments that the bank all calls the same have a rhythm once the owner has named them" do
    bring_in(*mixed_up)
    assert_empty ahead.all
    named("Online Payment", "97", "94").each { |payment| call payment, "Example Cloud" }
    bill = ahead.all.sole
    assert_equal ["Online Payment (Example Cloud)", "2027-03-12", "94.00kr"], [bill.name, bill.due_on.to_s, bill.money.to_s]
  end

  test "one that the bank calls that by itself counts with the ones the owner has named" do
    bring_in(*mixed_up.reject { |_, _, on| on == Date.new(2026, 3, 12) }, ["Example Cloud", "-94", Date.new(2026, 3, 12)])
    assert_empty ahead.all
    call named("Online Payment", "97").sole, "Example Cloud"
    assert_equal [["Example Cloud", "2027-03-12"]], ahead.all.map { |bill| [bill.name, bill.due_on.to_s] }
  end

  test "naming one payment doesn't split up a bill that has a rhythm already, and the next one has that name too" do
    bring_in(*(0..11).map { |back| ["DD 4411", "-149", Date.new(2026, 12, 5) << back] })
    call owner.movements.find_by!(date: Date.new(2026, 11, 5)), "Pet insurance"
    regular = RegularPayments.new(owner, [@account]).all.sole
    assert_equal ["DD 4411 (Pet insurance)", "month", 12], [regular.name, regular.rhythm.name, regular.payments.size]

    # It can't tell which one to use.
    call owner.movements.find_by!(date: Date.new(2026, 4, 5)), "Cat insurance"
    assert_equal "DD 4411", RegularPayments.new(owner, [@account]).all.sole.name
  end

  test "naming something else that the bank calls the same doesn't rename a bill" do
    films = (0..11).map { |back| ["Online Payment", "-99", Date.new(2026, 12, 5) << back] }
    bring_in(*films, ["Online Payment", "-120", Date.new(2026, 11, 20)])
    name = -> { RegularPayments.new(owner, [@account]).all.sole.name }
    # It's the one just before the latest, but it cost something else.
    call named("Online Payment", "120").sole, "Example Cloud"
    assert_equal "Online Payment", name.call
    call named("Online Payment", "120").sole, ""
    call owner.movements.find_by!(date: Date.new(2026, 3, 5)), "Example Cloud"
    assert_equal "Online Payment", name.call

    # Most of them say what it is.
    (1..7).each { |back| call owner.movements.find_by!(date: Date.new(2026, 12, 5) << back), "Example Films" }
    call owner.movements.find_by!(date: Date.new(2026, 3, 5)), ""
    assert_equal "Online Payment (Example Films)", name.call
  end

  test "a named payment belongs to the line with its name, not to another that the bank calls the same" do
    plan = Plan.start(owner, account_ids: [@account.id], ends_on: Date.new(2027, 1, 29))
    films = plan.lines.create!(kind: "other", name: "Online Payment", amount: "99", account: @account, regular_key: "online payment")
    cloud = plan.lines.create!(kind: "other", name: "Online Payment (Example Cloud)", amount: "120", account: @account, regular_key: "example cloud")
    travel_to PAYDAY.noon + 2.days
    bring_in ["Online Payment", "-100", PAYDAY + 2]
    call Movement.find_by!(description: "Online Payment"), "Example Cloud"
    assert_equal [0, 1], [films, cloud].map { |line| progress(plan, line).payments.size }

    # Without that line it still isn't the other one, unless it cost almost the same or that has its name.
    cloud.destroy!
    films.update!(amount: "80")
    assert_empty progress(plan, films).payments
    films.update!(amount: "99")
    assert_equal 1, progress(plan, films).payments.size
    films.update!(amount: "80", name: "Example Cloud")
    assert_equal 1, progress(plan, films).payments.size
  end

  test "a bill that was in the last plan before the owner named it isn't left over if the new plan has it" do
    bring_in(*mixed_up)
    travel_to Date.new(2027, 2, 26).noon
    last = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 13))
    old = last.lines.create!(kind: "other", name: "Online Payment", amount: "94", account: @account, regular_key: "online payment", due_on: Date.new(2027, 3, 12))
    named("Online Payment", "97", "94").each { |payment| call payment, "Example Cloud" }
    travel_to Date.new(2027, 3, 14).noon
    plan = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 31))
    left = -> { PlanSuggestions.new(Plan.find(plan.id)).forgotten.select { |some| some.why.include?("last plan") }.map(&:name) }
    line = plan.lines.find_by!(regular_key: "example cloud")
    assert_equal "bill", line.kind
    assert_empty left.call
    line.update!(kind: "other")
    assert_empty left.call

    # That's for something else.
    old.update!(amount: "40")
    assert_equal ["Online Payment"], left.call
  end

  test "a bill ahead that the owner named is paid once something like it comes, but not by just anything with the bank's words" do
    bring_in(*mixed_up)
    named("Online Payment", "97", "94").each { |payment| call payment, "Example Cloud" }
    travel_to Date.new(2027, 3, 10).noon
    bring_in ["Online Payment", "-60", Date.new(2027, 3, 9)]
    assert_equal "2027-03-12", ahead.all.first.due_on.to_s
    bring_in ["Online Payment", "-96", Date.new(2027, 3, 10)]
    assert_equal ["2028-03-12"], ahead.all.map { |bill| bill.due_on.to_s }

    # Once it has a name too, it's simply the latest one.
    call named("Online Payment", "96").sole, "example cloud"
    assert_equal ["2028-03-10"], ahead.all.map { |bill| bill.due_on.to_s }
  end

  test "a plan ticks off a bill that the owner named, before its new payment has that name" do
    bring_in(*mixed_up)
    named("Online Payment", "97", "94").each { |payment| call payment, "Example Cloud" }
    travel_to Date.new(2027, 2, 26).noon
    plan = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 31))
    line = plan.lines.find_by!(name: "Online Payment (Example Cloud)")
    travel_to Date.new(2027, 3, 12).noon
    bring_in ["Online Payment", "-50", Date.new(2027, 3, 11)]
    assert_empty progress(plan, line).payments
    bring_in ["Online Payment", "-97", Date.new(2027, 3, 12)]
    assert_equal [97_00], progress(plan, line).payments.map { |payment| payment.money.minor_units }

    # The owner knows best, even if the amounts say something else.
    call named("Online Payment", "97").first, "Something else"
    assert_empty progress(plan, line).payments
    call named("Online Payment", "50").sole, "Example Cloud"
    assert_equal [50_00], progress(plan, line).payments.map { |payment| payment.money.minor_units }
  end

  test "a reference that's different each time doesn't hide that the owner's bill was paid" do
    bring_in(*mixed_up.map.with_index { |(_, amount, on), number| ["ONLINE *#{4400 + number} #{on.strftime("%b").upcase}", amount, on] })
    owner.movements.select { |payment| %w[-97 -94].include?((payment.money_entries.sole.money.minor_units / 100).to_s) }.each { |payment| call payment, "Example Cloud" }
    travel_to Date.new(2027, 2, 26).noon
    plan = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 31))
    line = plan.lines.find_by!(regular_key: "example cloud")
    travel_to Date.new(2027, 3, 12).noon
    bring_in ["OFFLINE *5522 MAR", "-94", Date.new(2027, 3, 11)]
    assert_empty progress(plan, line).payments
    assert_equal "2027-03-12", ahead.all.first.due_on.to_s
    bring_in ["ONLINE *5523 MAR", "-94", Date.new(2027, 3, 12)]
    assert_equal 1, progress(plan, line).payments.size
    assert_equal ["2028-03-12"], ahead.all.map { |bill| bill.due_on.to_s }
  end

  test "the end of an account number isn't a reference" do
    one, other = %w[1234 9876].map { |ending| "To account ending #{ending}" }
    assert_not PaymentName.same_kind?(one, other)
    assert PaymentName.same_kind?(one, one.upcase)
  end

  test "a plan knows a named bill with a long name from the bank" do
    long = "Online Payment With A Very Long Name That Goes On " * 4
    bring_in(*mixed_up.map { |_, amount, on| [long, amount, on] })
    owner.movements.select { |payment| %w[-97 -94].include?((payment.money_entries.sole.money.minor_units / 100).to_s) }.each { |payment| call payment, "Example Cloud" }
    travel_to Date.new(2027, 2, 26).noon
    plan = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 31))
    line = plan.lines.find_by!(regular_key: "example cloud")
    assert_operator line.name.size, :<=, 200
    assert line.name.end_with?("... (Example Cloud)")
    travel_to Date.new(2027, 3, 12).noon
    bring_in [long, "-94", Date.new(2027, 3, 12)]
    assert_equal 1, progress(plan, line).payments.size
  end

  test "a named bill that came after the last plan isn't left over, before its new payment has that name" do
    bring_in(*mixed_up)
    named("Online Payment", "97", "94").each { |payment| call payment, "Example Cloud" }
    travel_to Date.new(2027, 2, 26).noon
    Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 12))
    travel_to Date.new(2027, 3, 14).noon
    left = -> { PlanSuggestions.new(Plan.find(@next.id)).forgotten.select { |some| some.name.include?("Example Cloud") } }
    @next = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 31))
    @next.lines.where(regular_key: "example cloud").destroy_all
    assert left.call.any?
    travel 1.hour
    bring_in ["Online Payment", "-50", Date.new(2027, 3, 13)]
    assert left.call.any?
    bring_in ["Online Payment", "-94", Date.new(2027, 3, 13)]
    assert_empty left.call
  end

  test "a bill that was planned before the owner named it is still planned" do
    bring_in(*mixed_up)
    travel_to Date.new(2027, 2, 26).noon
    plan = Plan.start(User.find(owner.id), account_ids: [@account.id], ends_on: Date.new(2027, 3, 10))
    line = plan.lines.create!(kind: "other", name: "Online Payment", amount: "94", account: @account, regular_key: "online payment")
    named("Online Payment", "97", "94").each { |payment| call payment, "Example Cloud" }
    suggested = -> { PlanSuggestions.new(Plan.find(plan.id)).forgotten.map(&:regular_key) }
    assert_empty ahead.soon
    assert_not_includes suggested.call, "example cloud"

    # That could be for something else that the bank calls the same.
    line.update!(amount: "40")
    assert_equal ["Online Payment (Example Cloud)"], ahead.soon.map(&:name)
    assert_includes suggested.call, "example cloud"
  end

  test "another way to write the bank's name isn't a name from the owner, but it's kept" do
    bring_in ["NETBANK FILMS", "-90", PAYDAY]
    payment = Movement.sole
    call payment, "Netbank Films"
    assert_equal ["Netbank Films", nil], [payment.name, payment.own_name]
    assert MovementForm.for(payment).save
    assert_equal "Netbank Films", payment.reload.name
  end

  test "very long names still fit in a plan" do
    long = "Example Shop With A Name That Goes On And On " * 4
    bring_in(*(1..6).map { |back| [long, "-149", Date.new(2027, 1, 5) << back] })
    owner.movements.find_each { |payment| call payment, "Something else that goes on " * 7 }
    plan = Plan.start(owner, account_ids: [@account.id], ends_on: Date.new(2027, 1, 29))
    assert_equal 200, plan.lines.find_by!(kind: "bill").name.size
  end

  private

  # A bank that says the same about everything, whatever it was for.
  def mixed_up
    [["2025-01-20", "40"], ["2025-03-12", "97"], ["2025-03-30", "12"], ["2025-08-02", "300"], ["2026-01-03", "25"], ["2026-03-12", "94"], ["2026-04-01", "700"], ["2026-11-11", "9"]]
      .map { |on, amount| ["Online Payment", "-#{amount}", Date.parse(on)] }
  end

  def bring_in(*payments)
    @said = [*@said, *payments.map { |name, amount, on| bank_payment(amount, name, on:) }].sort_by { |payment| payment["booking_date"] }
    with_bank do |bank|
      bank.payments = @said
      @bank_account ||= connect_bank(bank).bank_accounts.first.tap { |some| some.update!(account: @account) }
      BankFetch.new(@bank_account.reload).call
    end
    assert_ledger_balances
  end

  def named(bank_name, *amounts)
    owner.movements.newest_first.select { |payment| payment.bank_name == bank_name && amounts.include?((payment.money_entries.sole.money.minor_units / -100).to_s) }
  end

  def form(payment, name) = MovementForm.new(movement: payment, **MovementForm.for(payment).attributes.symbolize_keys, description: name)

  def call(payment, name) = assert(form(payment, name).save)

  def ahead = BillsAhead.new(User.find(owner.id))

  def progress(plan, line) = Plan.find(plan.id).then { |fresh| fresh.progress.leaving(fresh.saved_lines.find { |some| some.id == line.id }) }
end
