require "test_helper"

class HealthCheckTest < ActionDispatch::IntegrationTest
  test "says when Tuppence is running" do
    get "/up"
    assert_response :success
  end
end
