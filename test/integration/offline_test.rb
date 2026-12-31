require "test_helper"

class OfflineTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  WORKER = Rails.public_path.join("service-worker.js").read

  test "browsers fetch the offline page again whenever it changes" do
    files = WORKER[/^const FILES = .*/].scan(%r{/[\w.-]+}) | WORKER[/^const PAGE = .*/].scan(%r{/[\w.-]+})
    assert_equal %w[/icon.svg /nunito.woff2 /offline.html], files.sort

    digest = Digest::SHA256.hexdigest(files.sort.map { |file| Rails.public_path.join(file.delete_prefix("/")).binread }.join).first(12)
    assert_includes WORKER, %(const KEPT = "offline-#{digest}"), "Change KEPT in public/service-worker.js to this"
  end

  test "sending a payment again doesn't add it twice" do
    account = add_account
    sign_in_as_owner
    get new_movement_url(kind: "spending")
    key = css_select("input[name=sent_key]").first["value"]
    send = ->(amount, sent_key: key, kind: "spending") {
      post movements_url, params: {kind:, sent_key:, movement: {description: "Harbour Café", date: Date.current, account_id: account.id, amount:}}
    }

    # A form that wasn't right hasn't been used up.
    assert_no_difference(-> { Movement.count }) { send.call("lots") }
    assert_difference(-> { Movement.count }, 1) { 2.times { send.call("45") } }
    assert_redirected_to movements_path(month: Date.current.strftime("%Y-%m"))
    assert_equal SentForm::AGAIN, flash[:notice]

    # Something else was typed, so they decide.
    assert_no_difference(-> { Movement.count }) { send.call("54") }
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: SentForm::CHANGED
    assert_select "input[name='movement[amount]'][value='54']"
    fresh = css_select("input[name=sent_key]").first["value"]
    assert_not_equal key, fresh
    assert_difference(-> { Movement.count }, 1) { send.call("54", sent_key: fresh) }

    # Two of the same are fine from two forms, and so is a form without a key.
    assert_difference(-> { Movement.count }, 2) { 2.times { send.call("45", sent_key: nil) } }
    assert_ledger_balances
  end

  test "nor does sending an expected payment again" do
    account = add_account
    sign_in_as_owner
    get new_expected_payment_url
    key = css_select("input[name=sent_key]").first["value"]
    send = ->(amount) {
      post expected_payments_url, params: {sent_key: key, expected_payment: {name: "Example Yarn", amount:, account_id: account.id, paid_on: Date.current}}
    }

    assert_difference(-> { ExpectedPayment.count }, 1) { 2.times { send.call("45") } }
    assert_redirected_to expected_payments_path
    assert_equal SentForm::AGAIN, flash[:notice]
    assert_no_difference(-> { ExpectedPayment.count }) { send.call("54") }
    assert_select "[role=alert]", text: SentForm::CHANGED
  end

  test "used forms are forgotten after a while" do
    old = owner.sent_forms.create!(key: "old", digest: "x", created_at: 8.days.ago)
    assert_equal :saved, SentForm.once(owner, key: "new", contents: {}) { true }
    assert_not SentForm.exists?(old.id)
    assert_equal :again, SentForm.once(owner, key: "new", contents: {}) { flunk }
  end

  test "only the owner's browser gets it ready" do
    owner
    get root_url
    assert_select "meta[name=service-worker]", 0

    sign_in_as_owner
    get root_url
    assert_select "meta[name=service-worker][content='/service-worker.js']"
  end
end
