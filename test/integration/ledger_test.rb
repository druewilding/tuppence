require "test_helper"

class LedgerPagesTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup { sign_in_as_owner }

  test "a payment's page has its account in the sidebar, and a transfer has the one it was opened from" do
    from, to = add_account("From"), add_account("To")
    transfer = add_movement("transfer", "40", account: from, to_account_id: to.id)
    here = -> { css_select("aside a[aria-current=page]").map { |link| link.text.strip } }

    get account_url(to)
    assert_select "a[href=?]", edit_movement_path(transfer, account: to)
    {edit_movement_url(transfer, account: to) => "To", edit_movement_url(transfer) => "From", edit_movement_url(transfer, account: 0) => "From",
     new_movement_url(kind: "income", account: to) => "To"}.each do |url, name|
      get url
      assert_equal [name], here.call
    end

    # It isn't there until it's saved.
    spending = add_movement("spending", "5", account: from)
    patch movement_url(spending), params: {movement: {description: "", date: Date.current, account_id: to.id, amount: "5"}}
    assert_response :unprocessable_content
    assert_equal ["From"], here.call

    empty = add_account("Old")
    [["income", "5"], ["spending", "5"]].each { |kind, amount| add_movement(kind, amount, account: empty) }
    empty.close
    get edit_movement_url(empty.movements.first)
    assert_equal ["Money"], here.call
  end

  test "the sidebar still says where you are on the pages under a page" do
    category = owner.accounts.categories.first
    movement = add_movement("spending", "30", account: add_account)
    {category_url(category, month: "2026-12") => "Categories", edit_category_url(category) => "Categories", new_rule_url => "Rules",
     new_unseen_account_url => "Transfers", edit_movement_url(movement) => "Everyday", new_movement_url => "Money"}.each do |url, name|
      get url
      assert_equal [name], css_select("aside a[aria-current=page]").map { |link| link.text.strip }
    end
  end

  test "the sidebar links to the headings that are on the page" do
    get rules_url
    assert_select "aside .klods-toc--sub", 0
    account = add_account
    add_movement("spending", "30", account:, description: "Example Shop")
    add_movement("income", "50", account:, description: "Example Work")

    {movements_url => ["Where it went", "Where it came from", "Payments"], movements_url(month: "2026-01") => [], rules_url => ["Still to sort"], transfers_url => [MoneyHelper::UNSEEN], categories_url(month: "2026-01") => ["Where it went", "Money out", "Money in"]}.each do |url, labels|
      get url
      links = css_select("aside .klods-toc--sub a")
      assert_equal labels, links.map { |link| link.text.strip }
      links.each { |link| assert_select "main h2#{link["href"]}, .klods-content h2#{link["href"]}", 1 }
    end
  end

  test "the sidebar lists the accounts under Accounts, and says which one this is" do
    account = add_account("Everyday")
    add_account("Bills")
    old = add_account("Old")
    old.close

    get root_url
    assert_select "aside .klods-toc--sub a[href^='/accounts/']", 0
    get accounts_url
    assert_equal %w[Bills Everyday], css_select("aside .klods-toc--sub a").map { |link| link.text.strip }
    assert_equal ["Accounts"], css_select("aside a[aria-current=page]").map { |link| link.text.strip }
    [account_url(account), edit_account_url(account)].each do |url|
      get url
      assert_equal ["Everyday"], css_select("aside a[aria-current=page]").map { |link| link.text.strip }
    end
    get new_file_import_url
    assert_select "aside .klods-toc--sub a", 2
    get account_url(old)
    assert_equal ["Accounts"], css_select("aside a[aria-current=page]").map { |link| link.text.strip }
  end

  test "favourite accounts come first, and are on the home page" do
    account = add_account("Pocket")
    add_account("Bills")
    get root_url
    assert_select "h2", "Your accounts"

    post star_account_url(account)
    follow_redirect!
    assert_select "h1 [aria-label=favourite]"
    get accounts_url
    assert_equal %w[Pocket Bills], css_select("main .klods-list strong").map(&:text)
    get root_url
    assert_select "h2", "Favourite accounts"
    assert_select "a[href='#{account_path(account)}']", /Pocket/
    assert_select "main a[href^='/accounts/']", 1

    post unstar_account_url(account)
    assert_not account.reload.starred?
    account.close
    post star_account_url(account)
    assert_not account.reload.starred?
  end

  test "a payment that's open on top of a page shows that page again" do
    movement = add_movement("spending", "30", account: add_account, description: "Milk")
    top = {"Turbo-Frame" => "modal"}

    get edit_movement_url(movement), headers: top
    assert_select "turbo-frame#modal h2", "Change Milk"
    assert_select "aside", 0
    patch movement_url(movement), params: {movement: {amount: "lots"}}, headers: top
    assert_response :unprocessable_content
    assert_select "turbo-frame#modal .klods-error"

    delete movement_url(movement), headers: top
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=refresh][scroll=preserve]:not([request-id])", 1
    get movements_url
    assert_select "[role=status]", "Deleted Milk."
  end

  test "payments are under the day they happened" do
    account = add_account
    [0, 1, 9].each { |days| add_movement("spending", "5", account:, date: days.days.ago.to_date) }
    days = [Date.current, 1.day.ago, 9.days.ago].map { |day| day.to_fs(:day) }
    get root_url
    assert_equal ["Today, #{days[0]}", "Yesterday, #{days[1]}", days[2]], css_select(".day__name").map(&:text)
  end

  test "accounts have a line of how their balance has changed" do
    account = add_account(starting_balance: "100")
    new_one = add_account("New", opened_on: Date.current)
    add_movement("spending", "30", account:, date: 1.week.ago.to_date)

    get accounts_path
    assert_select ".klods-sparkline", 1
    assert_select ".klods-sparkline .klods-chart-color-danger", 0
    get account_path(account)
    assert_equal "#{Date.current.to_fs(:day)}: 70.00kr", css_select(".klods-chart__words").last.text
    assert_equal [Date.current.months_ago(3).to_fs(:day), "Today"], css_select(".klods-chart__ends span").map(&:text)
    assert_select ".klods-line-chart .klods-chart-color-danger", 0
    assert_equal %w[0kr 20kr 40kr 60kr 80kr 100kr], css_select(".klods-chart__axis text").map(&:text)
    assert_select ".balance-history dl", /Highest\s+100.00kr\s+#{8.days.ago.to_date.to_fs(:day)}\s+Lowest\s+70.00kr/
    add_movement("spending", "80", account:)
    get account_path(account)
    assert_select ".klods-line-chart__line.klods-chart-color-danger", 1
    get account_path(new_one)
    assert_select ".klods-line-chart", 0
    new_one.close
    get account_path(new_one)
    assert_response :success
  end

  test "money needs an account first, and moving it needs two" do
    get movements_url
    assert_response :success
    get new_movement_url
    assert_redirected_to new_account_url

    add_account
    get new_movement_url
    assert_response :success
    get new_movement_url(kind: "transfer")
    assert_redirected_to new_account_url
  end

  test "problems are shown next to what was typed" do
    post accounts_url, params: {account: {name: "Everyday", kind: "current", currency: "", opened_on: "", starting_balance: "lots"}}
    assert_response :unprocessable_content
    assert_select "#account_currency-error", "needs choosing"
    assert_select "input[name='account[starting_balance]'][value=lots]"

    account = add_account
    post movements_url, params: {kind: "spending", movement: {description: "Coffee", date: "2026-02-31", account_id: account.id, amount: "4x"}}
    assert_response :unprocessable_content
    assert_select "#movement_amount-error", /doesn't look like an amount/
    assert_select "#movement_date-error"
  end

  test "the ledger's own accounts and movements can't be reached" do
    account = add_account(starting_balance: "10")
    hidden = owner.ledger_account("opening")

    get account_url(hidden)
    assert_response :not_found
    patch movement_url(account.movements.first), params: {movement: {amount: "1"}}
    assert_response :not_found
    post accounts_url, params: {account: {name: "Sneaky", kind: "spending", currency: "", opened_on: ""}}
    assert_response :unprocessable_content
  end

  test "an account's currency can't be changed" do
    account = add_account
    patch account_url(account), params: {account: {name: "Daily", kind: "cash", currency: "GBP", opened_on: account.opened_on, starting_balance: "0"}}

    assert_redirected_to account_url(account)
    assert_equal ["Daily", "DKK"], account.reload.values_at(:name, :currency)
  end

  test "deleting an account that's been used takes its name" do
    account = add_account
    add_movement("spending", "5", account:)

    [{}, {typed_name: "Savings"}, {typed_name: ""}, {typed_name: {a: 1}}].each do |params|
      delete account_url(account), params: params
      assert_response :unprocessable_content
      assert Account.exists?(account.id)
    end
    delete account_url(account), params: {typed_name: " everyday "}
    assert_redirected_to accounts_url
    assert_not Account.exists?(account.id)
  end

  test "the wrong name never deletes an account, even one that hasn't been used" do
    account = add_account(starting_balance: "5")
    delete account_url(account), params: {typed_name: "Savings"}

    assert_response :unprocessable_content
    assert Account.exists?(account.id)
    delete account_url(account)
    assert_not Account.exists?(account.id)
  end

  test "a transfer form opened before it became spending isn't saved" do
    account = add_account
    savings = add_account("Savings")
    old = add_account("Old")
    transfer = add_movement("transfer", "50", account:, to_account_id: old.id)
    old.remove(even_if_used: true)
    patch movement_url(transfer), params: {kind: "transfer", movement: {description: "x", date: Date.current, account_id: account.id, to_account_id: savings.id, amount: "50"}}

    assert_response :unprocessable_content
    assert_select "[role=alert]", /has changed since you opened it/
    assert_select "input[name=kind][value=spending]"
    assert_equal "Something", transfer.reload.description
  end

  test "a closed account is out of the way until it's reopened" do
    account = add_account
    add_account("Savings")
    post close_account_url(account)
    assert_redirected_to account_url(account)

    get new_movement_url(account: account.id)
    assert_select "#movement_account_id option", text: "Everyday (DKK)", count: 0
    get accounts_url
    assert_select "h2", "Closed"
    get edit_account_url(account)
    assert_redirected_to account_url(account)
    patch account_url(account), params: {account: {starting_balance: "5"}}
    assert_redirected_to account_url(account)
    assert_equal "0.00kr", account.balance.to_s

    post reopen_account_url(account)
    get edit_account_url(account)
    assert_response :success
  end

  test "an account with money in it can't be closed" do
    account = add_account(starting_balance: "5")
    post close_account_url(account)

    assert_redirected_to edit_account_url(account)
    assert_not account.reload.closed?
  end

  test "any month in the address works, even a strange one" do
    account = add_account
    ["2026-13", "0000-01", "9999-12", "nonsense", ""].each do |month|
      get movements_url(month:)
      assert_response :success
      get account_url(account, month:)
      assert_response :success
    end
    get movements_url(month: {a: 1})
    assert_response :success
  end

  test "a month is always named, even if money only moved between accounts" do
    from, to = add_account, add_account("Rainy day", kind: "savings")
    date = Date.current.prev_month
    add_movement("transfer", "5", account: from, to_account_id: to.id, date:)
    get movements_url(month: date.strftime("%Y-%m"))
    assert_select "h2", date.strftime("Payments in %B %Y"), 1
    assert_select "h2", text: "Payments", count: 0

    add_movement("spending", "5", account: from, date:)
    get movements_url(month: date.strftime("%Y-%m"))
    assert_select "h2", date.strftime("%B %Y"), 1
    assert_select "h2", "Payments"
  end

  test "the links to other months are above everything that's about the month" do
    account = add_account(opened_on: Date.new(2025, 1, 1))
    groceries = owner.accounts.categories.find_by!(name: "Groceries")
    unseen = owner.accounts.create!(kind: "unseen", name: "Elsewhere")
    month = Date.current.beginning_of_month << 1
    [month, month << 1].each { |date| [groceries, unseen].each { |place| add_movement("spending", "5", account:, category_id: place.id, date:) } }
    here, before = [month, month << 1].map { |start| start.strftime("%Y-%m") }

    {movements_url(month: here) => [movements_path(month: before, anchor: "month"), "#money-month > .klods-pagination#month:first-child"],
     account_url(account, month: here) => [account_path(account, month: before, anchor: "payments"), ".klods-prose:has(#payments) + .klods-pagination"],
     unseen_account_url(unseen, month: here) => [unseen_account_path(unseen, month: before, anchor: "payments"), ".klods-prose:has(#payments) + .klods-pagination"],
     category_url(groceries, month: here) => [category_path(groceries, month: before), "main section:first-child .klods-pagination"]}.each do |url, (address, place)|
      get url
      assert_select ".klods-pagination[aria-label=Months]", 1
      assert_select "#{place} a[rel=prev][href=?]", address
    end
  end

  test "Tuppence sleeps through a month with nothing in it, but only on the page for all accounts" do
    account = add_account
    add_movement("spending", "5", account:)
    get movements_url
    assert_select ".mascot--asleep", 0
    get movements_url(month: "2020-01")
    assert_select ".klods-empty-state .mascot--asleep"
    assert_select ".klods-empty-state", /Nothing in or out this month/
    get account_url(account, month: "2020-01")
    assert_select ".mascot--asleep", 0
  end

  test "a payment's note is on its page and under it in lists, and can be changed or taken away" do
    account = add_account
    payment = add_movement("spending", "90", account:, description: "Harbour Café", note: "With <Sam>\r\n" + "Good cake. " * 20)
    get movements_url
    assert_select ".money-row__note", /\AWith <Sam> Good cake.*\.\.\.\z/
    get shop_url(payment)
    assert_select ".money-row__note", 1

    get edit_movement_url(payment)
    assert_select "textarea[name='movement[note]']", /With <Sam>\nGood cake/
    assert_select ".klods-help", /AI apps only see it if you let them/
    owner.update!(ai_features: false)
    get edit_movement_url(payment)
    assert_select ".klods-help", text: /AI apps/, count: 0

    change = {description: "Harbour Café", date: Date.current, account_id: account.id, amount: "90"}
    # A form from before there were notes.
    patch movement_url(payment), params: {movement: change}
    assert_match(/Good cake/, payment.reload.note)
    patch movement_url(payment), params: {movement: {**change, note: "a" * 1001}}
    assert_response :unprocessable_content
    assert_select ".klods-error", /too long/
    # It got another one since the form was opened, and the owner left the note alone.
    patch movement_url(payment), params: {movement: {**change, note: "", note_was: ""}}
    assert_match(/Good cake/, payment.reload.note)
    patch movement_url(payment), params: {movement: {**change, note: " ", note_was: payment.note}}
    assert_nil payment.reload.note
    get movements_url
    assert_select ".money-row__note", 0
  end

  test "what the owner writes stays out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    logged = filter.filter("account" => {"name" => "x", "starting_balance" => "x"}, "typed_name" => "x", "movement" => {"description" => "x", "note" => "x", "note_was" => "x", "amount" => "x", "arriving" => "x"}, "expected_payment" => {"name" => "x", "note" => "x", "note_was" => "x"}, "user" => {"about_owner" => "x", "about_owner_was" => "x"})

    assert_not_includes logged.to_s, '"x"'
  end
end
