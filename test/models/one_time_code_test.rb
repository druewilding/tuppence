require "test_helper"

class OneTimeCodeTest < ActiveSupport::TestCase
  test "a code works once" do
    code = OneTimeCode.issue(:setup)

    assert_match(/\A([0-9A-Z]{4}-){3}[0-9A-Z]{4}\z/, code)
    assert OneTimeCode.redeem(:setup, code)
    assert_not OneTimeCode.redeem(:setup, code)
  end

  test "a code only works for its own purpose" do
    code = OneTimeCode.issue(:recovery)

    assert_not OneTimeCode.redeem(:setup, code)
    assert OneTimeCode.redeem(:recovery, code)
  end

  test "small slips in typing don't matter" do
    code = OneTimeCode.issue(:setup)
    typed = code.downcase.tr("-", " ").tr("0", "o").tr("1", "l")

    assert OneTimeCode.redeem(:setup, typed)
  end

  test "the code itself isn't stored" do
    code = OneTimeCode.issue(:setup)

    stored = OneTimeCode.last.attributes.values.join(" ")
    assert_not_includes stored, code
    assert_not_includes stored, code.delete("-")
  end

  test "codes made on the server expire, and replace the one before" do
    first = OneTimeCode.issue_on_server(:setup)
    second = OneTimeCode.issue_on_server(:setup)

    assert_not OneTimeCode.valid_code?(:setup, first)
    assert OneTimeCode.valid_code?(:setup, second)
    travel 61.minutes
    assert_not OneTimeCode.redeem(:setup, second)
  end

  test "a new set of recovery codes replaces the old one, but not a code made on the server" do
    from_server = OneTimeCode.issue_on_server(:recovery)
    old = OneTimeCode.replace_saved
    new = OneTimeCode.replace_saved

    assert_equal OneTimeCode::RECOVERY_CODES, new.uniq.size
    assert old.none? { |code| OneTimeCode.valid_code?(:recovery, code) }
    assert new.all? { |code| OneTimeCode.valid_code?(:recovery, code) }
    assert OneTimeCode.valid_code?(:recovery, from_server)
  end
end
