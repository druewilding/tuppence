require "test_helper"

# Chrome 158+ rejects the "*" origin that Capybara 3.40.0 uses to reset the browser after each test.
# Delete this module, and the prepend below it, once a Capybara release includes the fix.
module CapybaraChromeResetFix
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    super(cmd, {origin: session.server_url, storageTypes: "local_storage"}) if session&.server_url
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeResetFix)

# When a page is replaced while a test is looking at it, Chrome sometimes calls that an unknown error. Capybara tries
# again when something has gone from the page, so this tells it that's what happened.
module CapybaraReplacedPageFix
  private

  def catch_error?(error, errors = nil)
    super || (error.is_a?(Selenium::WebDriver::Error::UnknownError) && error.message.include?("does not belong to the document"))
  end
end
Capybara::Node::Base.prepend(CapybaraReplacedPageFix)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 1400] do |driver_options|
    driver_options.add_argument("--disable-search-engine-choice-screen")
    driver_options.add_preference("credentials_enable_service", false)
    driver_options.add_preference("profile.password_manager_leak_detection", false)
  end

  Capybara.default_max_wait_time = 5
  Capybara.enable_aria_label = true

  include SignInHelpers
  include ConnectedAppHelpers

  # Passkeys need a real name rather than an IP address.
  served_by host: "localhost", port: nil

  # Check forgery protection too, since the passkey script has to send its token.
  setup do
    ActionController::Base.allow_forgery_protection = true
    # Reading Chrome's messages clears away any from the last test.
    page.driver.browser.logs.get(:browser)
  end
  teardown do
    ActionController::Base.allow_forgery_protection = false
    @device&.remove!
  end

  private

  # A page counts as loaded just before its Stimulus controllers start, and until then, its links work as if there were none.
  # A busy computer can click in between, so this waits for them all.
  def visit(...)
    super
    Selenium::WebDriver::Wait.new(timeout: 5, message: "Stimulus controllers didn't start").until do
      page.evaluate_script(<<~JS)
        [...document.querySelectorAll("[data-controller]")].every((element) =>
          element.dataset.controller.trim().split(/\\s+/).every((name) =>
            window.Stimulus?.getControllerForElementAndIdentifier(element, name)))
      JS
    end
  end

  # Signs in without a passkey, for tests about something else.
  def sign_in_browser
    visit sign_in_url
    page.driver.browser.manage.add_cookie(name: sign_in_cookie, value: start_session.token)
  end

  # Gives Chrome a pretend device that keeps passkeys and always recognises its owner.
  def add_device
    @device = page.driver.browser.add_virtual_authenticator(
      Selenium::WebDriver::VirtualAuthenticatorOptions.new(
        transport: :internal, resident_key: true, user_verification: true, user_verified: true
      )
    )
  end

  # Shows pages at the size of a small phone. Chrome's window can't be narrower than 500 pixels, but it can pretend.
  def on_a_phone
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 360, height: 760, deviceScaleFactor: 1, mobile: true)
    yield
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  def assert_no_sideways_scrolling
    assert_equal page.evaluate_script("screen.width"), page.evaluate_script("document.documentElement.scrollWidth")
  end

  # `except` is for what a test does wrong on purpose.
  def assert_no_browser_problems(except: nil)
    assert_empty page.driver.browser.logs.get(:browser).map(&:message).reject { |message| except&.match?(message) }
  end
end
