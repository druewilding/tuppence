require "application_system_test_case"

# Takes the pictures for the front page, with bin/screenshots. It isn't one of the tests, so its name doesn't end in _test.
# Everything in it is made up: never use real shops, people or amounts.
class WelcomeScreenshots < ApplicationSystemTestCase
  include LedgerHelpers

  FOLDER = Rails.root.join("app/assets/images/welcome")
  # What fits in the frames on the page. These are CSS pixels, and each is two in the picture.
  SIZES = {"wide" => [1180, 760], "phone" => [360, 740]}.freeze
  # Wide enough for both currencies to be beside each other, or for more charts, in the same shape as the other wide ones.
  ROOMY = [1354, 872].freeze
  ROOMY_PAGES = %w[plan trends].freeze

  # Shop, category, what's usual to spend there, in cents, and how many days apart.
  EVERYDAY = [
    ["Moss & Barley", "Groceries", 3400..7800, 3], ["Corner Greengrocer", "Groceries", 900..2600, 5],
    ["Harbour Café", "Eating out", 650..1900, 6], ["Noodle Corner", "Eating out", 1800..3900, 11],
    ["Tall Tales Books", "Shopping", 1200..3400, 14], ["The Yarn Basket", "Crafts", 900..4200, 17],
    ["Starlight Cinema", "Fun", 1400..2800, 19], ["Tinker Trams", "Transport", 480..1250, 4]
  ].freeze
  # What there's a rule for, so it arrives without a category.
  RULES = {"moss & barley" => "Groceries", "harbour café" => "Eating out", "tinker trams" => "Transport", "willow energy" => "Bills", "climbing club" => "Health"}.freeze
  # Shop, category, amount in cents, and the day of the month.
  MONTHLY = [
    ["Hillside Homes", "Home", 98000, 1], ["Willow Energy", "Bills", 8450, 5], ["Bright Phones", "Bills", 1900, 8],
    ["Pebble Broadband", "Bills", 3200, 12], ["Climbing Club", "Health", 3900, 20], ["Kettle & Co Insurance", "Bills", 2650, 24]
  ].freeze

  # Quarterly and yearly bills: shop, category, amount in cents, when the next one is due and how many months apart they are.
  BILLS = [
    ["Babbling Brook Water", "Bills", 7200, "2027-01-14", 3], ["Acorn Home Insurance", "Home", 28600, "2027-02-09", 12],
    ["Honk & Co Car Insurance", "Transport", 41200, "2027-04-06", 12], ["Rusty Bucket Garage", "Transport", 18500, "2027-06-17", 12],
    ["Cloud Attic", "Bills", 9900, "2027-08-22", 12], ["Snug Boilers", "Home", 13500, "2027-10-05", 12]
  ].freeze

  setup do
    # Always the same day, so that the amounts never change, as the words beside the pictures mention some of them.
    @today = Date.new(2026, 12, 16)
    @payday = RegularPayments.last_working_day(@today << 1)
    @random = Random.new(8)
    travel_to @payday.noon
    add_money
    @plan = Plan.start(owner, account_ids: [@everyday.id, @pounds.id], ends_on: RegularPayments.last_working_day(@today))
    @plan.lines.find_by!(account: @everyday, kind: "savings").update!(amount: "250")
    @plan.lines.find_by!(account: @everyday, kind: "unexpected").update!(amount: "120")
    travel_to @today.noon
    spend((@payday + 1)..@today)
    CategorySorter.new(owner).call
    ["Lantern Festival", "Imaginary Zoo", "Otter Ferries"].each_with_index { |name, index| pay(@everyday, name, nil, 1450 + index * 820, @today - index) }
    fill_buckets
    sign_in_browser
    cdp("Emulation.setScrollbarsHidden", hidden: true)
  end

  test "pictures" do
    shoot "home", root_url
    shoot "plan", plan_url(@plan)
    shoot "buckets", buckets_url, sizes: ["phone"]
    shoot "bucket", bucket_url(owner.buckets.find_by!(name: "Holiday")), sizes: ["phone"]
    shoot "account", account_url(@everyday)
    shoot "to-sort", to_sort_index_url, sizes: ["phone"]
    shoot "rules", rules_url(anchor: "yours"), sizes: ["phone"]
    # These come last, as they need a more eventful year or more bills, which would change the amounts in the others.
    add_events
    shoot "trends", trends_url(anchor: "so-far")
    add_bills
    shoot "bills-ahead", bills_ahead_url
  end

  private

  def shoot(name, url, sizes: SIZES.keys)
    sizes.product(%w[light dark]).each do |size, mode|
      width, height = (ROOMY_PAGES.include?(name) && size == "wide") ? ROOMY : SIZES.fetch(size)
      look(width, height, mode, mobile: size == "phone")
      # Chrome uses the real date to decide whether the owner is still signed in, so that has to last.
      stub_const(Session, :IDLE_LIMIT, 100.years) do
        visit url
        yield if block_given?
        hide_version
        capture "#{name}-#{size}-#{mode}.webp"
      end
    end
  end

  def look(width, height, mode, mobile:)
    cdp("Emulation.setEmulatedMedia", features: [{name: "prefers-color-scheme", value: mode}])
    cdp("Emulation.setDeviceMetricsOverride", width:, height:, deviceScaleFactor: 2, mobile:)
  end

  # There's always a newer version than the one in a picture. It leaves its space behind, so nothing else moves.
  def hide_version
    page.execute_script("document.querySelectorAll('.menu__version').forEach((version) => version.style.visibility = 'hidden')")
  end

  # Nothing should be caught halfway, such as fading from light to dark.
  def capture(file)
    page.execute_script("document.getAnimations().filter((animation) => animation instanceof CSSTransition).forEach((fade) => fade.finish())")
    page.evaluate_async_script("document.fonts.ready.then(() => requestAnimationFrame(() => arguments[0]()))")
    File.binwrite(FOLDER.join(file), Base64.decode64(cdp("Page.captureScreenshot", format: "webp", quality: 82)["data"]))
  end

  def cdp(...) = page.driver.browser.execute_cdp(...)

  def add_money
    start = (@today << 13).beginning_of_month
    @everyday = add_account("Everyday", currency: "EUR", opened_on: start, starting_balance: "1850", starred: true)
    @pounds = add_account("Pounds", currency: "GBP", opened_on: start, starting_balance: "640", emoji: "💷", starred: true)
    @savings = add_account("Rainy day", currency: "EUR", kind: "savings", opened_on: start, starting_balance: "3200", emoji: "☔")
    spend(start..@payday)
    RULES.each { |words, name| owner.category_rules.new(words:, category: category(name)).change({}) }
  end

  # In the savings, which aren't in the plan, so that its amounts stay the same. Each is a goal, what goes in every month and for how many.
  def fill_buckets
    {["Holiday", "🏖️"] => [120000, 15000, 5], ["New bike", "🚲"] => [60000, 5000, 4], ["Presents", "🎁"] => [20000, 2500, 6], ["Yearly bills", "🗓️"] => [24000, 4000, 6]}.each do |(name, emoji), (goal, cents, times)|
      bucket = owner.buckets.create!(name:, emoji:, goal: Money.new(minor_units: goal, currency: "EUR"))
      bucket.amounts.create!(account: @savings, minor_units: cents)
      times.times { |back| bucket.entries.create!(account: @savings, minor_units: cents, name: "With your plan", made_on: RegularPayments.last_working_day(@today << (times - back))) }
    end
  end

  # Holidays, festivals and bills that went up, so that the months are different from each other.
  def add_events
    {
      "Travel" => [["Otter Ferries", 3, 21400], ["Seaside Stays", 4, 38600], ["Puffin Air", 8, 17200]],
      "Crafts" => [["Woolly Weekend", 1, 8650], ["The Yarn Basket", 5, 3900]], "Shopping" => [["Lamp & Ladder", 6, 14900], ["Second Sock", 9, 5200]],
      "Eating out" => [["Pancake Palace", 1, 5480], ["Noodle Corner", 4, 7300]], "Presents" => [["Badger's Toyshop", 1, 4350], ["Badger's Toyshop", 7, 2900]],
      "Home" => [["Paint & Pots", 2, 16200], ["Paint & Pots", 3, 9100], ["Paint & Pots", 5, 12700], ["Paint & Pots", 6, 8800]]
    }.each { |name, some| some.each { |shop, back, cents| pay(@everyday, shop, name, cents, (@today << back).change(day: 14)) } }
    [[8, 42000], [2, 18500], [5, 9000]].each { |back, cents| earn(@everyday, "Fern & Co", cents, (@today << back).change(day: 20)) }
    {"Bright Phones" => [2, 2150], "Pebble Broadband" => [5, 3600], "Climbing Club" => [3, 4200], "Kettle & Co Insurance" => [4, 2420]}.each do |name, (back, cents)|
      owner.movements.where(description: name, date: (@today << back).beginning_of_month..).each { |movement| cost(movement, cents) }
    end
    # A quiet month for these.
    owner.movements.where(description: ["Moss & Barley", "Tinker Trams", "Starlight Cinema"], date: (@today << 1).all_month).each { |movement| cost(movement, movement.leaving.money.abs.minor_units * 6 / 10) }
  end

  # They need two years of payments, so they're in an account that has been there for longer than the others.
  def add_bills
    house = add_account("House", currency: "EUR", opened_on: @today << 30, starting_balance: "4000", emoji: "🏠")
    BILLS.each do |name, kind, cents, due_on, apart|
      (1..24 / apart).each { |back| pay(house, name, kind, cents, Date.parse(due_on) << back * apart) }
    end
  end

  # The same payment for another amount.
  def cost(movement, cents)
    movement.record(description: movement.description, date: movement.date, from: @everyday, to: movement.category, amount: Money.new(minor_units: cents, currency: "EUR"))
  end

  def spend(days)
    days.each do |date|
      earn(@everyday, "Fern & Co", 271000, date) if date == RegularPayments.last_working_day(date)
      MONTHLY.each { |name, kind, cents, day| pay(@everyday, name, kind, cents, date) if date.day == day }
      EVERYDAY.each { |name, kind, cents, often| pay(@everyday, name, kind, @random.rand(cents), date) if (date.yday % often).zero? }
      pay(@pounds, "Puffin Storage", "Home", 4200, date) if date.day == 3
      pay(@pounds, "Seaside Stays", "Travel", @random.rand(3000..5500), date) if date.day == 13
      pay(@pounds, "Badger's Toyshop", "Presents", @random.rand(700..1900), date) if @random.rand(7).zero?
      move(@everyday, @savings, 25000, date) if date.day == 2
      move(@everyday, @pounds, 15000, date, arriving: 12930 - @random.rand(120)) if date.day == 6
    end
  end

  def category(name, kind: "spending") = owner.accounts.categories.find_by!(kind:, name:)

  def pay(account, name, kind, cents, date)
    kind = nil if RULES.key?(name.downcase)
    record("spending", name, date, account, kind ? category(kind) : owner.ledger_account("spending"), Money.new(minor_units: cents, currency: account.currency))
  end

  def earn(account, name, cents, date)
    record("income", name, date, category("Salary", kind: "income"), account, Money.new(minor_units: cents, currency: account.currency))
  end

  def move(from, to, cents, date, arriving: cents)
    record("transfer", "Transfer", date, from, to, Money.new(minor_units: cents, currency: from.currency), arriving: Money.new(minor_units: arriving, currency: to.currency))
  end

  def record(kind, description, date, from, to, amount, **)
    movement = owner.movements.new(kind:)
    raise movement.errors.full_messages.to_sentence unless movement.record(description:, date:, from:, to:, amount:, **)
  end
end
