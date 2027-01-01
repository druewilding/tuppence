require "test_helper"

class MonzoPagesTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers
  include MonzoHelpers
  include ActiveJob::TestHelper

  setup { sign_in_as_owner }

  test "from choosing Monzo to its payments" do
    with_monzo do |monzo|
      monzo.payments = [monzo_payment(-4_50, "Example Café", at: 300.days.ago)]
      monzo.balance = 100_00
      get new_bank_connection_url(country: "GB")
      assert_select "option", text: "Monzo"
      assert_select "a[href='#{new_file_import_path}']"

      connection = sign_in_to_monzo
      assert_redirected_to confirm_bank_connection_url(connection)
      follow_redirect!
      assert_select "h1", "One more step"

      post finish_bank_connection_url(connection)
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: /haven't approved it yet/

      monzo.approved_at = Time.current
      perform_enqueued_jobs { post finish_bank_connection_url(connection) }
      assert_redirected_to bank_connection_url(connection)
      travel 10.minutes
      get edit_bank_account_url(connection.bank_accounts.sole)
      assert_select "[role=note]", count: 0
      perform_enqueued_jobs { patch bank_account_url(connection.bank_accounts.sole), params: {account: {name: "Mine", kind: "current"}} }
      follow_redirect!
      assert_equal ["Example Café"], owner.movements.by_hand.map(&:description)
      assert_select "p", text: /balance matches/
    end
  end

  test "older payments that were missed are mentioned" do
    with_monzo do |monzo|
      bank_account = connect_monzo(monzo).bank_accounts.sole
      travel 10.minutes
      get edit_bank_account_url(bank_account)
      assert_select "[role=note]", text: /last 90 days/
    end
  end

  test "an account's page says which days are missing" do
    with_monzo do |monzo|
      bank_account = connect_monzo(monzo).bank_accounts.sole
      account = bank_account.open_account(name: "Mine", kind: "current")
      get account_url(account)
      assert_select "[role=note]", text: /may be missing/, count: 0
      bank_account.update!(last_fetched_at: Time.current, last_added: 0, last_unreadable: 0, missing_from: Date.new(2026, 8, 3), missing_until: Date.new(2026, 10, 5))
      get account_url(account)
      assert_select "[role=note]", text: /between Mon 3 Aug 2026 and Mon 5 Oct 2026 may be missing/
      assert_select "a", text: "Approve it again"
    end
  end

  test "the last step can't be used too late, twice or for another bank" do
    with_monzo do |monzo|
      connection = sign_in_to_monzo
      travel 2.hours
      get confirm_bank_connection_url(connection)
      assert_redirected_to new_bank_connection_url

      connection = connect_monzo(monzo)
      post finish_bank_connection_url(connection)
      assert_redirected_to new_bank_connection_url
    end
  end

  test "Monzo or Enable Banking can be set up without the other" do
    with_enable_banking do
      get new_bank_connection_url(country: "GB")
      assert_select "[role=note]", text: /Monzo is the only bank/
      post bank_connections_url, params: {country: "GB", bank: "Monzo"}
      assert_redirected_to new_bank_connection_url
    end
    with_enable_banking(enable_banking_key: "") do
      with_monzo do
        get new_bank_connection_url(country: "DK")
        assert_select "[role=note]", text: /TUPPENCE_ENABLE_BANKING_KEY/
        get new_bank_connection_url(country: "GB")
        assert_select "option", text: "Monzo"
      end
    end
  end

  test "an account's page says when Monzo's settings have gone" do
    account = with_monzo { |monzo| connect_monzo(monzo).bank_accounts.sole.open_account(name: "Mine", kind: "current") }
    get account_url(account)
    assert_select "[role=alert]", text: /TUPPENCE_MONZO_CLIENT_ID/
    NightlyFetchJob.perform_now
  end

  private

  def sign_in_to_monzo
    post bank_connections_url, params: {country: "GB", bank: "Monzo"}
    get monzo_approved_url(state: Rack::Utils.parse_query(URI(response.location).query)["state"], code: "x")
    BankConnection.last
  end
end
