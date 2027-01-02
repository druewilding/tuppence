require "test_helper"

class PlansTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include PlanHelpers

  setup { sign_in_as_owner }

  test "there's nothing to plan with until there's an account" do
    get new_plan_url
    assert_redirected_to new_account_url
  end

  test "Plan goes to the current one, or makes a new one once that's over" do
    plan = start
    get plans_url
    assert_redirected_to plan_url(plan)

    travel_to 32.days.from_now
    sign_in_as_owner
    get plans_url
    assert_redirected_to new_plan_url
    follow_redirect!
    assert_select "a[href='#{plan_path(plan)}']"
    assert_select "input[type=checkbox][checked]", 1
  end

  test "it warns about an account that runs out before payday, on the plan and at home" do
    travel_to PAYDAY.noon
    sign_in_as_owner
    here = add_account("Here", starting_balance: "100")
    plan = Plan.start(owner, account_ids: [here.id], ends_on: Date.new(2027, 1, 29))
    plan.lines.destroy_all
    union = plan.lines.create!(kind: "bill", account: here, name: "Example Union", amount: "300", due_on: Date.new(2027, 1, 14))
    plan.lines.create!(kind: "other", account: here, name: "From savings", amount: "-500")
    get plan_url(plan)
    assert_select ".klods-alert--warning", /Here needs more money by Thu 14 Jan 2027\.\s+It'll be 200\.00kr short when Example Union is due\. 500\.00kr is still to come, so make sure enough of it gets there before then\. Everyday spending comes on top of that\./

    plan.lines.create!(kind: "bill", account: here, name: "Example Phones", amount: "400", due_on: Date.new(2027, 1, 20))
    get root_url
    assert_select ".hero", /Your plan is 100\.00kr short in Here/
    assert_select "main li", /Here needs more money by Thu 14 Jan 2027\s+It'll be 200\.00kr short when Example Union is due, and 600\.00kr short by Wed 20 Jan 2027\. Move some there before then\./
    plan.lines.last.destroy!
    get root_url
    assert_select ".hero", /Your plan fits if you move some money in time, and there are 30 days until payday\./

    union.update!(paid: true)
    get plan_url(plan)
    assert_select ".klods-alert--warning", 0
    get root_url
    assert_select ".hero", /Your plan's on track/
  end

  test "on payday, the next plan comes first, after anything that was just paid for" do
    plan = start
    get plan_url(plan)
    assert_select ".button-row .klods-button--primary", "Change the plan"
    get new_plan_url
    assert_select "[role=note]", /already have a plan/
    assert_select "[role=note]", text: /last few days/, count: 0

    travel_to plan.ends_on.noon
    sign_in_as_owner
    get plan_url(plan)
    assert_select ".button-row .klods-button--primary[href=?]", new_plan_path, text: "Make your next plan"
    assert_select ".button-row a", text: "Make another plan", count: 0
    get new_plan_url
    assert_select "[role=note]", 1
    assert_select "[role=note]", /last few days\?\s+Tell me before.*finishes today.*wait for it/m
    assert_select "[role=note] a[href=?][data-modal]", new_expected_payment_path(paid_on: Date.yesterday)
    get new_expected_payment_url(paid_on: Date.yesterday)
    assert_select "input[type=date][value=?]", Date.yesterday.iso8601

    account = plan.accounts.first
    owner.expected_payments.create!(name: "Example Vet", amount: "300", account:, paid_on: Date.yesterday)
    owner.expected_payments.create!(name: "Lunch", amount: "50", account:, paid_on: Date.current)
    owner.expected_payments.create!(name: "Concert", amount: "300", account:, paid_on: 1.week.from_now)
    get new_plan_url
    assert_select "[role=note]", /already told me about Example Vet\./

    travel_to 1.week.from_now
    sign_in_as_owner
    get new_plan_url
    assert_select "[role=note]", /last few days/
    assert_select "[role=note]", text: /finishes today/, count: 0
    following = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    get plan_url(plan)
    assert_select ".button-row .klods-button--primary", "Change the plan"
    get new_plan_url
    assert_select "[role=note] a[href=?]", plan_path(following)
  end

  test "the next plan follows the one that finishes last, even if a shorter one was made since" do
    account = add_account
    long = owner.plans.create!(starts_on: Date.current, ends_on: 27.days.from_now, accounts: [account])
    short = owner.plans.create!(starts_on: 4.days.from_now, ends_on: 14.days.from_now, accounts: [account])
    {14 => short, 15 => nil, 27 => long, 28 => long}.each do |days, plan|
      travel(days.days) { plan ? assert_equal(plan, owner.plan_to_follow) : assert_nil(owner.plan_to_follow) }
    end
  end

  test "an AI app can help to make one, or change the one there is" do
    add_account
    get new_plan_url
    assert_select "[role=note]", 0
    assert_select "details", /can make a plan for you.*connect it to me.*box about making a plan ticked.*Make me a plan until payday/m
    make_token(scopes: "tuppence:read")
    get new_plan_url
    assert_select "details a[href=?]", connect_path, text: "disconnect it and connect it again"
    make_token(scopes: "tuppence:read tuppence:plans")
    get new_plan_url
    assert_select "details a", 0

    plan = Plan.start(owner, account_ids: owner.accounts.money.ids, ends_on: 20.days.from_now.to_date)
    get new_plan_url
    assert_select "[role=note] a[href=?]", plan_path(plan)
    assert_select "h2", text: "Earlier plans", count: 0
    assert_select "details", /can change the plan you have.*connect it again.*box about changing your plan ticked/m
  end

  test "Tuppence is happy when everything's paid, until the plan is over" do
    plan = start
    plan.lines.create!(kind: "bill", name: "Example Union", account: plan.accounts.first, amount: "10")
    get plan_url(plan)
    assert_select ".mascot--happy", 0
    plan.lines.update_all(paid: true)
    get plan_url(plan)
    assert_select ".plan-walk p", "30 days to go until payday. Everything that had to be paid by then has been!"
    assert_select ".plan-walk .mascot--happy"

    travel_to 32.days.from_now
    sign_in_as_owner
    get plan_url(plan)
    assert_select ".plan-walk .mascot--happy", 0
    assert_select ".plan-walk p", /This plan is finished.* with 1 of its 1 payment done/
  end

  test "it says how the whole plan is going, with a line for each currency" do
    plan = start
    here = plan.accounts.sole
    abroad = add_account("Abroad", currency: "GBP")
    plan.add_account(abroad.id)
    plan.lines.destroy_all
    eating = owner.accounts.categories.find_by!(name: "Eating out")
    [[here, "900"], [abroad, "90"]].each { |account, amount| plan.lines.create!(kind: "category", name: "Eating out", category: eating, account:, amount:) }
    plan.lines.create!(kind: "bill", name: "Example Union", account: here, amount: "10", due_on: 3.days.from_now.to_date)
    get plan_url(plan)
    assert_select ".plan-walk p", "30 days to go until payday. 1 payment to go. It's 910.00kr short in Everyday and £90.00 short in Abroad, so something needs to change."
    assert_select ".plan-walk .mascot--sad", 0
    assert_select ".plan-tile", 2
    assert_select ".plan-tile dd", "900.00kr 203.22kr per week"
    assert_select ".plan-tile dd", "£90.00 £20.32 per week"
    assert_select ".plan-tile", /Next to pay\s+Example Union\s+10\.00kr, about/

    travel_to plan.ends_on.noon
    sign_in_as_owner
    get plan_url(plan)
    assert_select ".plan-walk p", /\APayday is today\./
    assert_select ".plan-tile dd", "900.00kr until payday"
  end

  test "a plan says which app made it, if one did" do
    account = add_account
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    get plan_url(plan)
    assert_select "p", text: /made this plan for you/, count: 0
    plan.update!(made_by: "Claude")
    get plan_url(plan)
    assert_select "p", /Claude made this plan for you on/
  end

  test "a plan without accounts says so" do
    add_account
    post plans_url, params: {plan: {ends_on: 30.days.from_now.to_date, account_ids: [""]}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /at least one account/
  end

  test "things that have gone, or make no sense, are left out" do
    plan = start
    patch plan_url(plan), params: {do: "remove-999", plan: {ends_on: plan.ends_on, lines: {"999" => {amount: "5"}, plan.lines.first.id => "nonsense"}}}
    assert_redirected_to edit_plan_url(plan)
    patch plan_url(plan), params: {do: "remember-nonsense", plan: {ends_on: plan.ends_on}}
    assert_redirected_to edit_plan_url(plan)
    patch plan_url(plan), params: {plan: {ends_on: "never"}}
    assert_response :unprocessable_content
    assert_equal 3, plan.lines.count
  end

  test "a line can't be moved to another account, or another plan's line changed" do
    plan = start
    other = Plan.start(owner, account_ids: [add_account("Other").id], ends_on: 20.days.from_now.to_date)
    patch plan_url(plan), params: {plan: {ends_on: plan.ends_on, lines: {plan.lines.first.id => {account_id: other.accounts.sole.id, amount: "5"}, other.lines.first.id => {amount: "7"}}}}

    assert_equal [plan.accounts.sole.id, 5_00], plan.lines.reload.first.then { |line| [line.account_id, line.minor_units] }
    assert_equal 0, other.lines.reload.first.minor_units
  end

  test "a line can be taken out even if its amount makes no sense" do
    plan = start
    line = plan.lines.first
    patch plan_url(plan), params: {do: "remove-#{line.id}", plan: {ends_on: plan.ends_on, lines: {line.id => {amount: "lots"}}}}
    assert_redirected_to edit_plan_url(plan)
    assert_not PlanLine.exists?(line.id)
  end

  test "how many times stays on the page when something else needs another look" do
    plan = start
    line, other = plan.lines.first(2)
    line.update!(times: 5, repeats: true)
    patch plan_url(plan), params: {plan: {ends_on: plan.ends_on, lines: {line.id => {times: "", amount: "5"}, other.id => {amount: "lots"}}}}
    assert_response :unprocessable_content
    assert_select "input[name='plan[lines][#{line.id}][times]'][value='1']"
  end

  test "a new plan can be changed straight away, and saving shows how it's going" do
    account = add_account(starting_balance: "3100")
    post plans_url, params: {plan: {ends_on: 30.days.from_now.to_date, account_ids: [account.id]}}
    plan = owner.plans.sole
    assert_redirected_to edit_plan_url(plan)
    patch plan_url(plan), params: {do: "save", plan: {ends_on: plan.ends_on, added: {name: "Shoes", amount: "620", account_id: account.id}}}
    assert_redirected_to plan_url(plan)
    follow_redirect!
    assert_select "form.plan", false
    assert_select "p", /30 days to go until payday\. 1 payment to go, and it all fits/
    assert_select ".klods-donut__slice", 2
    assert_select ".plan-line", /Shoes/
  end

  test "a finished plan says how it turned out, and not what's left" do
    plan = start
    plan.lines.create!(account: plan.accounts.sole, kind: "other", name: "Shoes", minor_units: 620_00)
    travel_to 32.days.from_now
    sign_in_as_owner
    get plan_url(plan)
    assert_select "p", /This plan is finished/
    assert_select "h3", "I never saw these paid"
    assert_select ".klods-donut", false
  end

  test "the owner sees what an app changed, and can undo it" do
    plan = start
    line = plan.lines.create!(kind: "bill", name: "Gym", account: plan.accounts.first, amount: "300")
    line.minor_units = 250_00
    change = PlanChange.make(plan, app: make_token.connected_app, changed: [line], added: [PlanLine.new(plan:, account: line.account, kind: "other", name: "Dentist", minor_units: 800_00)])
    get plan_url(plan)
    assert_select "div", "Changed Gym in Everyday: 300.00kr became 250.00kr"
    assert_select "div", "Added Dentist in Everyday: 800.00kr"

    delete plan_change_url(change)
    assert_redirected_to plan_url(plan)
    follow_redirect!
    assert_select "small", /Claude · .* · undone/
    assert_select "form[action='#{plan_change_path(change)}']", 0
    assert_equal [300_00], plan.lines.reload.map(&:minor_units).reject(&:zero?)
  end

  test "someone else's changes can't be undone" do
    other = User.create!(passkey_handle: "other")
    account = add_account("Theirs", user: other)
    plan = Plan.start(other, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    change = PlanChange.make(plan, app: make_token(user: other).connected_app, removed: [plan.lines.first])
    delete plan_change_url(change)
    assert_response :not_found
    assert_nil change.reload.undone_at
  end

  test "saving an old page keeps what an app has changed since" do
    plan = start
    gym, rent = %w[Gym Rent].map { |name| plan.lines.create!(kind: "bill", name:, account: plan.accounts.first, amount: "300") }
    get edit_plan_url(plan)
    seen = css_select("input[name='plan[seen]']").sole["value"]
    gym.minor_units = 250_00
    PlanChange.make(plan, app: make_token.connected_app, changed: [gym])
    lines = {gym.id => {amount: "300.00"}, rent.id => {amount: "400"}}
    patch plan_url(plan), params: {do: "save", plan: {ends_on: plan.ends_on, seen:, lines:}}
    assert_equal [250_00, 400_00], [gym, rent].map { |line| line.reload.minor_units }
    assert_match(/kept what an AI app changed.*Gym/, flash[:notice])

    # Now they've seen it.
    patch plan_url(plan), params: {do: "save", plan: {ends_on: plan.ends_on, seen: PlanChange.last.id, lines:}}
    assert_equal [300_00, "Saved."], [gym.reload.minor_units, flash[:notice]]
  end

  test "a change made while the page is being drawn isn't overwritten" do
    plan = start
    gym = plan.lines.create!(kind: "bill", name: "Gym", account: plan.accounts.first, amount: "300")
    app = make_token.connected_app
    changed = false
    # As soon as the page has read its lines.
    meanwhile = ->(event) do
      next if changed || event.payload[:name] != "PlanLine Load"

      changed = true
      line = PlanLine.find(gym.id)
      line.minor_units = 250_00
      PlanChange.make(line.plan, app:, changed: [line])
    end
    ActiveSupport::Notifications.subscribed(meanwhile, "sql.active_record") { get edit_plan_url(plan) }
    assert_select "input[name='plan[lines][#{gym.id}][amount]'][value='300.00']"
    seen = css_select("input[name='plan[seen]']").sole["value"]
    patch plan_url(plan), params: {do: "save", plan: {ends_on: plan.ends_on, seen:, lines: {gym.id => {amount: "300.00"}}}}
    assert_equal 250_00, gym.reload.minor_units
    assert_match(/kept what an AI app changed/, flash[:notice])
  end

  test "the owner hears what was kept even if something else needs another look" do
    plan = start
    gym, rent = %w[Gym Rent].map { |name| plan.lines.create!(kind: "bill", name:, account: plan.accounts.first, amount: "300") }
    gym.minor_units = 250_00
    PlanChange.make(plan, app: make_token.connected_app, changed: [gym])
    patch plan_url(plan), params: {do: "save", plan: {ends_on: plan.ends_on, seen: 0, lines: {gym.id => {amount: "320"}, rent.id => {amount: "abc"}}}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /kept what an AI app changed.*Gym/
    assert_select "input[name='plan[lines][#{gym.id}][amount]'][value='250.00']"
    assert_equal [250_00, 300_00], [gym, rent].map { |line| line.reload.minor_units }
  end

  test "looking at what an account would bring uses what's typed, and changes nothing" do
    plan = start
    account = plan.accounts.sole
    buffer = plan.lines.find_by!(kind: "buffer")
    pocket = add_account("Pocket", starting_balance: "50")
    typed = {plan: {ends_on: plan.ends_on + 5, lines: {buffer.id => {amount: "20"}}, added: {name: "To Pocket", amount: "100", account_id: account.id}}}
    before = plan.reload.attributes
    assert_no_difference(["PlanLine.count", "PlanAccount.count"]) { preview(plan, pocket, typed) }
    assert_response :success
    assert_select "h2", "Add Pocket to your plan?"
    assert_select "strong", "50.00kr"
    assert_select "button[name=do][value='include-#{pocket.id}'][form=plan-form]"
    assert_equal [before, 0], [plan.reload.attributes, buffer.reload.minor_units]

    preview(plan, pocket, plan: {ends_on: plan.ends_on, lines: {buffer.id => {amount: "lots"}}})
    assert_select "p", /needs another look first/
    [account, add_account("Theirs", user: User.create!(passkey_handle: "other"))].each do |other|
      preview(plan, other, plan: {ends_on: plan.ends_on})
      assert_select "p", /can't add that account/
    end
    patch preview_account_plan_url(plan, pocket), params: typed
    assert_redirected_to edit_plan_url(plan)
    assert_equal [account], plan.reload.accounts.to_a
  end

  test "the preview is for as long as what's typed, and says what has already happened" do
    travel_to Date.new(2026, 12, 30).noon
    account, pocket = add_account(starting_balance: "9000"), add_account("Pocket", starting_balance: "9000")
    (1..12).each { |back| add_movement("spending", "49", account: pocket, description: "Example Radio", date: Date.new(2027, 1, 5) << back) }
    plan = Plan.start(owner, account_ids: [account.id], ends_on: Date.new(2027, 1, 29))
    plan.lines.create!(account:, kind: "transfer", name: "To Pocket", regular_key: "to:#{pocket.id}", amount: "1500", paid: true)
    preview(plan, pocket, plan: {ends_on: Date.new(2027, 2, 26)})
    assert_select ".plan-line .klods-numeric", "2 × 49.00kr"
    assert_select ".plan-line--paid", /To Pocket.*Done.*0\.00kr/m
  end

  test "taking an account out saves the rest, whatever was typed there" do
    plan = start
    pocket = add_account("Pocket")
    get edit_plan_url(plan)
    assert_select "button[value^=exclude]", 0
    plan.add_account(pocket.id)
    get edit_plan_url(plan)
    assert_select "button[value^=exclude]", 2

    mine, theirs = [plan.accounts.first, pocket].map { |account| plan.lines.find_by!(account:, kind: "buffer") }
    patch plan_url(plan), params: {do: "exclude-#{pocket.id}", plan: {ends_on: plan.ends_on, lines: {mine.id => {amount: "20"}, theirs.id => {amount: "lots"}}}}
    assert_redirected_to edit_plan_url(plan)
    assert_equal "Removed Pocket from this plan.", flash[:notice]
    assert_equal [1, 20_00], [plan.plan_accounts.count, mine.reload.minor_units]
    # The last one stays.
    patch plan_url(plan), params: {do: "exclude-#{mine.account_id}", plan: {ends_on: plan.ends_on}}
    assert_equal ["Saved. Everyday is still here, as a plan needs an account.", 1], [flash[:notice], plan.plan_accounts.count]
    # So does what was typed there.
    patch plan_url(plan), params: {do: "exclude-#{mine.account_id}", plan: {ends_on: plan.ends_on, lines: {mine.id => {amount: "200"}}}}
    assert_equal 200_00, mine.reload.minor_units
  end

  test "names and amounts stay out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    params = {"plan" => {"ends_on" => "2027-01-29", "lines" => {"1" => {"amount" => "5", "times" => "2"}}, "added" => {"name" => "Sam's present"}}}
    assert_no_match(/Sam|"5"|"2"/, filter.filter(params).to_json)
  end

  private

  def preview(plan, account, typed) = patch(preview_account_plan_url(plan, account), params: typed, headers: {"Turbo-Frame" => "modal"})

  def start = Plan.start(owner, account_ids: [add_account.id], ends_on: 30.days.from_now.to_date)
end
