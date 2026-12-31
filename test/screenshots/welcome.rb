require "application_system_test_case"

# Takes the pictures for the front page, with bin/screenshots. It isn't one of the tests, so its name doesn't end in _test.
# Everything in it is made up: never use real shops, people or amounts.
class WelcomeScreenshots < ApplicationSystemTestCase
  include LedgerHelpers

  FOLDER = Rails.root.join("app/assets/images/welcome")
  # What fits in the frames on the page. These are CSS pixels, and each is two in the picture.
  SIZES = {"wide" => [1180, 760], "phone" => [360, 740]}.freeze
  # Wide enough for both currencies to be beside each other, in the same shape as the other wide ones.
  PLAN_SIZE = [1354, 872].freeze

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

  setup do
    # The middle of this month, as Chrome uses the real date to decide whether the owner is still signed in.
    @today = Date.current.change(day: 16)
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
    sign_in_browser
    cdp("Emulation.setScrollbarsHidden", hidden: true)
  end

  test "pictures" do
    groceries = category("Groceries")
    shoot "home", root_url
    shoot "plan", plan_url(@plan)
    shoot "categories", categories_url
    shoot "account", account_url(@everyday)
    shoot "category", category_url(groceries), sizes: ["phone"]
    shoot "to-sort", to_sort_index_url, sizes: ["phone"]
    shoot "shop", shop_url(owner.movements.find_by!(description: "The Yarn Basket")), sizes: ["phone"]
    shoot("search", movements_url, sizes: ["phone"]) do
      fill_in "Find a name or an amount", with: "yarn"
      assert_selector "#money-found strong", text: "The Yarn Basket", minimum: 2
      page.execute_script("document.activeElement.blur()")
    end
    shoot "rules", rules_url(anchor: "yours"), sizes: ["phone"]
  end

  private

  def shoot(name, url, sizes: SIZES.keys)
    sizes.product(%w[light dark]).each do |size, mode|
      width, height = (name == "plan" && size == "wide") ? PLAN_SIZE : SIZES.fetch(size)
      look(width, height, mode, mobile: size == "phone")
      visit url
      yield if block_given?
      hide_version
      capture "#{name}-#{size}-#{mode}.webp"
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
