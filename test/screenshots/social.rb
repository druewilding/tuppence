require "application_system_test_case"

# Takes the picture that shows when someone shares the front page, with bin/screenshots. social.html is what it looks like,
# with the newest pictures from welcome.rb in it.
class SocialScreenshot < ApplicationSystemTestCase
  PICTURE = Rails.root.join("app/assets/images/welcome/social.jpg")
  # All that Chrome needs, at the addresses that social.html expects. It may not be allowed to open the files by itself.
  FOLDERS = %w[/app/assets /test/screenshots].freeze

  test "picture for sharing" do
    browser = page.driver.browser
    browser.execute_cdp("Emulation.setEmulatedMedia", features: [{name: "prefers-color-scheme", value: "light"}])
    browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 1200, height: 630, deviceScaleFactor: 1, mobile: false)
    files = Rack::URLMap.new(FOLDERS.index_with { |folder| Rack::Files.new(Rails.root.join(folder.delete_prefix("/")).to_s) })
    server = Capybara::Server.new(files).boot
    visit "http://#{server.host}:#{server.port}/test/screenshots/social.html"
    assert_selector "h1", text: "Tuppence"
    page.evaluate_async_script("document.fonts.ready.then(() => requestAnimationFrame(() => arguments[0]()))")
    assert page.evaluate_script("document.images.length === 2 && [...document.images].every((image) => image.naturalWidth) && [...document.fonts].some((font) => font.status === 'loaded')")
    File.binwrite(PICTURE, Base64.decode64(browser.execute_cdp("Page.captureScreenshot", format: "jpeg", quality: 88)["data"]))
  end
end
