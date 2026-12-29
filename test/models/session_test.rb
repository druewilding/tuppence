require "test_helper"

class SessionTest < ActiveSupport::TestCase
  include SignInHelpers

  test "is found by its token, which isn't stored" do
    session = start_session

    assert_equal session, Session.find_by_token(session.token)
    assert_not_includes session.attributes.values.join(" "), session.token
    assert_nil Session.find_by_token(session.token_digest)
    assert_nil Session.find_by_token("")
    assert_nil Session.find_by_token(nil)
  end

  test "ends after 30 days without use, but use keeps it going" do
    session = start_session

    travel 29.days
    assert Session.find_by_token(session.token).used
    travel 29.days
    assert Session.find_by_token(session.token)
    travel 2.days
    assert_nil Session.find_by_token(session.token)
  end
end
