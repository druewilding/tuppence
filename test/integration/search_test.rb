require "test_helper"

class SearchTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup { sign_in_as_owner }

  test "it finds payments from any month, with or without Turbo" do
    get movements_url
    assert_select "#money-find", 0
    account = add_account
    add_movement("spending", "10", account:, description: "Blue yarn", date: 6.months.ago.to_date)
    get movements_url
    assert_select "#money-find input[type=search]"

    post find_movements_url, params: {looking_for: "yarn"}
    assert_select "#money-found .day strong", "Blue yarn"
    assert_select "#money-said", "1 payment"
    assert_select "#money-find input[value=yarn]"
    post find_movements_url, params: {looking_for: "yarn"}, as: :turbo_stream
    assert_select "turbo-stream[target=money-found]", /Blue yarn/
    post find_movements_url, params: {looking_for: ""}, as: :turbo_stream
    assert_select "turbo-stream[target=money-found] .stack", 0
  end

  test "it says how many there are when they don't all fit" do
    account = add_account
    51.times { add_movement("spending", "10", account:, description: "Coffee") }
    post find_movements_url, params: {looking_for: "coffee"}
    assert_select "#money-said", "The latest 50 of 51 payments. Another word would find fewer."
    assert_select "#money-found .day .klods-list > li", 50
  end

  test "what the owner looks for stays out of the logs" do
    log = StringIO.new
    Rails.logger.broadcast_to(extra = ActiveSupport::Logger.new(log)) if Rails.logger.respond_to?(:broadcast_to)
    post find_movements_url, params: {looking_for: "embarrassing"}
    assert_match(/looking_for.*FILTERED/, log.string)
    assert_no_match(/embarrassing/, log.string)
  ensure
    Rails.logger.stop_broadcasting_to(extra) if extra
  end
end
