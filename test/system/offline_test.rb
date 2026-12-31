require "application_system_test_case"

class OfflineTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup do
    @account = add_account
    add_movement("spending", "45", account: @account, description: "Harbour Café")
    sign_in_browser
    visit root_url
    # Chrome gets it ready in the background.
    page.driver.browser.execute_async_script("navigator.serviceWorker.ready.then(arguments[0])")
    assert page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const check = () => navigator.serviceWorker.controller ? done(true) : setTimeout(check, 50)
      check()
    JS
  end

  teardown { connect }

  test "it says so when it can't be reached, and then goes back to the same page" do
    disconnect
    visit account_url(@account)
    assert_offline_page
    assert_current_path account_path(@account)
    assert page.evaluate_async_script("document.fonts.load('1rem Nunito').then((fonts) => arguments[0](fonts.length > 0))")

    click_on "Try again"
    assert_offline_page

    connect
    click_on "Try again"
    assert_text "Harbour Café"
  end

  test "it goes back by itself once there's a connection again" do
    disconnect
    visit account_url(@account)
    assert_offline_page

    connect
    execute_script("dispatchEvent(new Event('online'))")
    assert_text "Harbour Café"
  end

  test "links lead to it too" do
    disconnect
    click_on "See all accounts"
    assert_offline_page
    assert_current_path accounts_path
  end

  test "it's the same when only Tuppence has stopped" do
    stop_running
    click_on "See all accounts"
    assert_offline_page

    visit account_url(@account)
    assert_offline_page
    assert_no_text "Bad gateway"
  end

  test "a payment that would open on top of the page leads to it too" do
    visit account_url(@account)
    disconnect
    find(".klods-list__link", text: "Harbour Café").click
    assert_offline_page
  end

  test "it only keeps the offline page, never anything about the owner's money" do
    visit account_url(@account)
    kept = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      caches.keys()
        .then((names) => Promise.all(names.map(async (name) => (await (await caches.open(name)).keys()).map((request) => new URL(request.url).pathname))))
        .then((paths) => done(paths.flat().sort()))
    JS
    assert_equal %w[/icon.svg /nunito.woff2 /offline.html], kept
  end

  private

  def assert_offline_page
    assert_selector "h1", text: "I can't get through"
  end

  # Hangs up on everything, as losing the connection does. Chrome's own offline setting leaves out the service worker.
  def disconnect
    answer { |env| env["rack.hijack"].call.close && [200, {}, []] }
  end

  # What the proxy says when Tuppence isn't running.
  def stop_running
    answer { |_env| [502, {"content-type" => "text/html"}, ["<h1>Bad gateway</h1>"]] }
  end

  def answer(&) = Rails.application.define_singleton_method(:call, &)

  def connect
    Rails.application.singleton_class.remove_method(:call) if Rails.application.singleton_methods(false).include?(:call)
  end
end
