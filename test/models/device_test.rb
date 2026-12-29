require "test_helper"

class DeviceTest < ActiveSupport::TestCase
  test "names common browsers" do
    {
      "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1" => "Safari on iPhone",
      "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Mobile Safari/537.36" => "Chrome on Android",
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36 Edg/150.0.0.0" => "Edge on Windows",
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:150.0) Gecko/20100101 Firefox/150.0" => "Firefox on Mac",
      "something else" => "A browser",
      nil => "A browser"
    }.each { |user_agent, name| assert_equal name, Device.name_for(user_agent) }
  end
end
