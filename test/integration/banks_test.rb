require "test_helper"

class BanksTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers
  include ActiveJob::TestHelper

  setup { sign_in_as_owner }

  test "from choosing a bank to its payments" do
    with_bank do |bank|
      bank.payments = [bank_payment("-45.00", "Example Café")]
      bank.balance = "100.00"
      get new_bank_connection_url(country: "DK")
      assert_select "option", text: PretendBank::NAME
      assert_no_match(/form-action/, response.headers["Content-Security-Policy"])

      connection = connect
      assert_redirected_to bank_connection_url(connection)
      follow_redirect!
      assert_select "li", text: /Everyday account, ending 1234/

      perform_enqueued_jobs { patch bank_account_url(connection.bank_accounts.sole), params: {account: {name: "Mine", kind: "current"}} }
      follow_redirect!
      assert_select "h1", /Mine/
      assert_select "p", text: /balance matches/
      assert_select "strong", text: "Example Café"

      get accounts_url
      assert_select "strong", text: PretendBank::NAME
    end
  end

  test "the bank hears about the owner's browser, but not from their own computer" do
    with_bank do |bank|
      bank_account = connect.bank_accounts.sole
      bank_account.open_account(name: "Mine", kind: "current")
      perform_enqueued_jobs do
        post fetch_bank_account_url(bank_account), headers: {"User-Agent" => "Example", "X-Forwarded-For" => "203.0.113.7"}
        post fetch_bank_account_url(bank_account)
      end
      first, second = bank.asked.select { |asked| asked.first == :transactions }.map(&:last)
      assert_equal ["203.0.113.7", "Example"], first.values_at("Psu-Ip-Address", "Psu-User-Agent")
      assert_empty second
    end
  end

  test "one button fetches from every bank, apart from a first fetch that would lose older payments" do
    get accounts_url
    assert_select "form[action=?]", fetch_bank_accounts_path, count: 0
    with_bank do |bank|
      account = connect.bank_accounts.sole.tap { |some| some.open_account(name: "Mine", kind: "current") }
      perform_enqueued_jobs { account.reload.fetch_later }
      late = account.bank_connection.bank_accounts.create!(account.attributes.slice("uid", "label", "currency", "kind").merge(identification_hash: "late"))
      late.open_account(name: "Late", kind: "current")
      travel 1.day
      sign_in_as_owner
      assert_predicate late.reload, :history_at_risk?

      bank.payments = [bank_payment("-45.00", "Example Café")]
      assert_enqueued_jobs(1, only: BankFetchJob) do
        2.times { post fetch_bank_accounts_url, headers: {"Referer" => root_url} }
      end
      assert_redirected_to root_url
      [root_url, accounts_url].each do |page|
        get page
        assert_select "[role=status]", text: "Fetching payments for 1 account…"
        assert_select "form[action=?]", fetch_bank_accounts_path, count: 0
      end
      perform_enqueued_jobs
      get root_url
      assert_select "form[action=?]", fetch_bank_accounts_path
      assert_select "small", text: /Fetched less than a minute ago\. 1 new payment that time/

      bank.error = "ASPSP_ERROR"
      perform_enqueued_jobs { post fetch_bank_accounts_url, headers: {"Referer" => "https://elsewhere.example.com/"} }
      assert_redirected_to accounts_url
      follow_redirect!
      assert_select "small", text: /couldn't fetch payments for Mine/
      assert_select "small a[href=?]", account_path(account.reload.account), text: "See why"
      assert_select "small", text: /payments for Late/, count: 0
    end
  end

  test "fetching from every bank says what's new from those that worked, and which didn't" do
    first = ExampleBank.new
    first.accounts = [ExampleBank.account("one", uid: "one"), ExampleBank.account("two", uid: "two")]
    with_bank(first) do |bank|
      one, two = connect_bank(bank).bank_accounts.order(:id).to_a
      one.open_account(name: "One", kind: "current")
      two.open_account(name: "Two", kind: "current")
      bank.payments = [bank_payment("-45.00", "Example Café")]
      perform_enqueued_jobs { post fetch_bank_accounts_url }
      get root_url
      assert_select "small", text: /Fetched less than a minute ago\. 2 new payments that time/

      # One by itself, so the other's count is from another time.
      travel 1.hour
      perform_enqueued_jobs { post fetch_bank_account_url(one) }
      get root_url
      assert_select "small", text: "Fetched about 1 hour ago."

      travel 1.hour
      two.reload.update!(last_added: 10)
      answer = bank.method(:transactions).unbind
      bank.define_singleton_method(:transactions) do |uid, **options|
        raise BankSource::Error, "ASPSP_ERROR" if uid == "two"

        answer.bind_call(self, uid, **options)
      end
      perform_enqueued_jobs { post fetch_bank_accounts_url }
      get root_url
      assert_select "small", text: /Fetched less than a minute ago\. Nothing new that time/
      assert_select "small", text: /couldn't fetch payments for Two/
    end
  end

  test "fetching from every bank says so when a bank has ended its approval" do
    with_bank do |bank|
      bank_account = connect.bank_accounts.sole.tap { |some| some.open_account(name: "Mine", kind: "current") }
      perform_enqueued_jobs { bank_account.reload.fetch_later }
      bank.error = "EXPIRED_SESSION"
      perform_enqueued_jobs { post fetch_bank_accounts_url }
      [root_url, accounts_url].each do |page|
        get page
        assert_select "form[action=?]", fetch_bank_accounts_path, count: 0
        assert_select "small", text: /Fetched/, count: 0
        assert_select "small", text: /couldn't fetch payments for Mine/
      end
    end
  end

  test "an answer nobody asked for, one used twice and one that's too late" do
    with_bank do |bank|
      get approved_bank_connections_url(state: "guess", code: "x")
      assert_redirected_to new_bank_connection_url

      state = start
      get approved_bank_connections_url(state:, code: "x")
      get approved_bank_connections_url(state:, code: "x")
      assert_redirected_to new_bank_connection_url

      state = start
      travel 2.hours
      get approved_bank_connections_url(state:, code: "x")
      assert_redirected_to new_bank_connection_url
      assert_equal 1, bank.asked.size
    end
  end

  test "saying no at the bank" do
    with_bank do
      get approved_bank_connections_url(state: start, error: "access_denied")
      assert_redirected_to new_bank_connection_url(country: "DK")
      assert_equal 0, BankConnection.count
    end
  end

  test "a bank that isn't in the list, and one with a problem" do
    with_bank do |bank|
      post bank_connections_url, params: {country: "DK", bank: "Nonsense"}
      assert_response :unprocessable_content
      state = start
      bank.error = "ASPSP_ERROR"
      get approved_bank_connections_url(state:, code: "x")
      follow_redirect!
      assert_select "[role=alert]", text: /The bank had a problem/
    end
  end

  test "an account can only be brought in once, and into one with the same currency" do
    with_bank do
      pounds = add_account("Pounds", currency: "GBP")
      kroner = add_account("Kroner")
      bank_account = connect.bank_accounts.sole
      patch bank_account_url(bank_account), params: {account_id: pounds.id}
      assert_response :unprocessable_content
      patch bank_account_url(bank_account), params: {account_id: kroner.id}
      assert_redirected_to account_url(kroner)
      patch bank_account_url(bank_account), params: {account: {name: "Another", kind: "current"}}
      assert_redirected_to account_url(kroner)
      assert_equal 2, owner.accounts.money.count
    end
  end

  test "names that are taken, and kinds that aren't the owner's" do
    with_bank do
      add_account("Mine")
      bank_account = connect.bank_accounts.sole
      [["Mine", "current"], ["Other", "spending"]].each do |name, kind|
        patch bank_account_url(bank_account), params: {account: {name:, kind:}}
        assert_response :unprocessable_content
      end
      assert_nil bank_account.reload.account
    end
  end

  test "disconnecting keeps what's here, even if the bank doesn't answer" do
    with_bank do |bank|
      bank.payments = [bank_payment("-45.00")]
      connection = connect
      account = connection.bank_accounts.sole.open_account(name: "Mine", kind: "current")
      perform_enqueued_jobs { connection.bank_accounts.sole.fetch_later }
      bank.error = "ASPSP_ERROR"
      delete bank_connection_url(connection)
      assert_redirected_to accounts_url
      assert_equal 0, BankAccount.count
      assert_equal [1, 1], [account.movements.by_hand.count, account.bank_transactions.count]
      get account_url(account)
      assert_response :success
    end
  end

  test "an approval that's run out asks for another" do
    with_bank do
      connection = connect
      account = connection.bank_accounts.sole.open_account(name: "Mine", kind: "current")
      connection.update!(valid_until: 1.minute.ago)
      get account_url(account)
      assert_select "a[href='#{new_bank_connection_path(country: "DK", bank: PretendBank::NAME)}']"
      assert_select "form[action$='/fetch']", count: 0
    end
  end

  test "changing when an account starts fetches what's from then" do
    with_bank do |bank|
      bank.payments = [bank_payment("-5.00", "Early", on: 9.days.ago.to_date)]
      account = add_account("Mine", opened_on: 3.days.ago.to_date)
      bank_account = connect.bank_accounts.sole
      perform_enqueued_jobs do
        patch bank_account_url(bank_account), params: {account_id: account.id}
        assert_equal 0, account.movements.by_hand.count
        patch account_url(account), params: {account: {name: "Mine", kind: "current", opened_on: 10.days.ago.to_date.iso8601, starting_balance: "0"}}
      end
      assert_equal ["Early"], account.movements.by_hand.map(&:description)
    end
  end

  test "settings that are half done are explained" do
    with_enable_banking(enable_banking_key: "") do
      get new_bank_connection_url
      assert_select "[role=note]", text: /TUPPENCE_ENABLE_BANKING_KEY/
      post bank_connections_url, params: {country: "DK", bank: "x"}
      assert_redirected_to new_bank_connection_url
    end
  end

  test "the home page says when a bank needs approving again" do
    with_bank do
      connection = connect
      link = "a[href='#{new_bank_connection_path(country: "DK", bank: PretendBank::NAME)}']"
      connection.update!(ended_at: Time.current)
      get root_url
      assert_select link, count: 0

      connection.bank_accounts.sole.open_account(name: "Mine", kind: "current")
      get root_url
      assert_select "[role=note]", text: /no longer lets me in/
      assert_select link

      connection.update!(ended_at: nil)
      get root_url
      assert_select link, count: 0

      connection.update!(valid_until: 6.days.from_now)
      get root_url
      assert_select link, count: 0

      connection.update!(created_at: 170.days.ago)
      get root_url
      assert_select "[role=note]", text: /only lets me in until #{6.days.from_now.to_date.to_fs(:day)}/
      assert_select link

      owner.accounts.money.sole.close
      get root_url
      assert_select link, count: 0
    end
  end

  test "the home page says when fetching keeps going wrong" do
    with_bank do |bank|
      bank_account = connect.bank_accounts.sole
      account = bank_account.open_account(name: "Mine", kind: "current")
      perform_enqueued_jobs { bank_account.fetch_later }
      bank.error = "ASPSP_ERROR"
      travel 1.day
      perform_enqueued_jobs { bank_account.reload.fetch_later }
      get root_url
      assert_select "[role=note]", text: /haven't managed/, count: 0

      travel 2.days
      get root_url
      assert_select "[role=note]", text: /haven't managed to fetch payments for Mine since/
      assert_select "a[href='#{account_path(account)}']", text: "See what's going on"

      # It may never have got as far as saying why.
      bank_account.reload.update!(problem: nil)
      get root_url
      assert_select "[role=note]", text: /haven't managed/

      bank.error = nil
      perform_enqueued_jobs { bank_account.reload.fetch_later }
      get root_url
      assert_select "[role=note]", text: /haven't managed/, count: 0
    end
  end

  test "the home page says when the bank won't show an account" do
    with_bank do
      bank_account = connect.bank_accounts.sole
      bank_account.open_account(name: "Mine", kind: "current")
      bank_account.update!(uid: nil, last_fetched_at: Time.current)
      get root_url
      assert_select "[role=note]", text: /won't show me payments for Mine/
    end
  end

  test "a first fetch that failed suggests approving again, once the bank may give less" do
    with_bank do |bank|
      connection = connect
      bank_account = connection.bank_accounts.sole
      account = bank_account.open_account(name: "Mine", kind: "current")
      again = "a[href='#{new_bank_connection_path(country: "DK", bank: PretendBank::NAME)}']"
      bank.error = "ASPSP_ERROR"
      perform_enqueued_jobs { bank_account.fetch_later }
      get root_url
      assert_select "[role=note]", text: /haven't managed to fetch any payments for Mine yet/
      get account_url(account)
      assert_select "form[action$='/fetch']"
      assert_select again, count: 0

      connection.update!(created_at: 2.hours.ago)
      get account_url(account)
      assert_select "p", text: /full history for an hour/
      assert_select "form[action$='/fetch']"
      assert_select again
    end
  end

  test "an account's page says when the settings have stopped working" do
    account = with_bank { connect.bank_accounts.sole.open_account(name: "Mine", kind: "current") }
    with_enable_banking(enable_banking_key: "") do
      get account_url(account)
      assert_select "[role=alert]", text: /TUPPENCE_ENABLE_BANKING_KEY/
      assert_select "form[action$='/fetch']", count: 0
    end
  end

  private

  def start
    post bank_connections_url, params: {country: "DK", bank: PretendBank::NAME}
    Rack::Utils.parse_query(URI(response.location).query)["state"]
  end

  def connect
    get approved_bank_connections_url(state: start, code: "x")
    BankConnection.approved.last
  end
end
