require "test_helper"

class PrivateByDefaultTest < ActionDispatch::IntegrationTest
  # Everything a stranger can reach. Think hard before adding to it.
  OPEN = %w[
    rails/health#show setups#show setups#create setups#options sign_ins#new sign_ins#create sign_ins#options
    recoveries#new recoveries#create home#index
    doorkeeper/metadata#show oauth/tokens#create oauth/tokens#revoke
  ].freeze

  test "every page sends strangers to sign in, unless it's meant to be open" do
    owner
    checked = 0

    Rails.application.routes.routes.each do |route|
      action = route.defaults.values_at(:controller, :action).join("#")
      next if route.internal || route.defaults[:controller].blank? || OPEN.include?(action)

      path = route.path.spec.to_s.sub("(.:format)", "").gsub(/:\w+/, "1")
      process route.verb.downcase.to_sym, path
      assert_redirected_to sign_in_url, "#{route.verb} #{path} is open to strangers"
      checked += 1
    end

    assert_operator checked, :>=, 12
  end

  test "strangers are sent to setup until there's an owner" do
    get root_url
    assert_redirected_to setup_url
  end

  test "strangers see no menu" do
    owner
    get sign_in_url

    assert_response :success
    assert_select "aside", count: 0
    assert_select "header form", count: 0
  end

  test "browsers don't keep copies of pages" do
    sign_in_as_owner
    get root_url
    assert_equal "no-store", response.headers["Cache-Control"]
  end
end
