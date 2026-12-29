require "test_helper"
require "rake"

class RecoveryTest < ActionDispatch::IntegrationTest
  test "a recovery code gets you back in, once" do
    owner
    code = OneTimeCode.replace_saved.first

    post recover_path, params: {code:}
    assert_redirected_to security_url
    follow_redirect!
    assert_response :success

    delete sign_out_path
    post recover_path, params: {code:}
    assert_response :unprocessable_content
  end

  test "wrong codes don't, and nor does a setup code" do
    owner
    setup_code = OneTimeCode.issue_on_server(:setup)

    ["", "0000-0000-0000-0000", setup_code].each do |code|
      post recover_path, params: {code:}
      assert_response :unprocessable_content
    end
  end

  test "there's nothing to recover before there's an owner" do
    post recover_path, params: {code: OneTimeCode.issue_on_server(:recovery)}
    assert_response :unprocessable_content
  end

  test "recovery codes are shown once" do
    sign_in_as_owner
    post recovery_codes_path

    codes = css_select("pre").text.split
    assert_equal OneTimeCode::RECOVERY_CODES, codes.size
    assert codes.all? { |code| OneTimeCode.valid_code?(:recovery, code) }
    get security_url
    codes.each { |code| assert_not_includes response.body, code }
  end

  test "the server's commands make codes, for a new copy or one with an owner" do
    Rails.application.load_tasks if Rake::Task.tasks.none? { it.name == "tuppence:setup_code" }

    code = run_task("tuppence:setup_code")[/code: (\S+)/, 1]
    assert OneTimeCode.valid_code?(:setup, code)
    assert_raises(SystemExit) { run_task("tuppence:recovery_code") }

    owner
    code = run_task("tuppence:recovery_code")[/code: (\S+)/, 1]
    assert OneTimeCode.valid_code?(:recovery, code)
    assert_raises(SystemExit) { run_task("tuppence:setup_code") }
  end

  private

  def run_task(name)
    capture_io { Rake::Task[name].execute }.first
  end
end
