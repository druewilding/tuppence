require "test_helper"

class FileImportsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include NatwestHelpers

  setup { sign_in_as_owner }

  test "seeing what's in a file, then adding it" do
    upload natwest_file([20.days.ago.to_date, "BAC", "EXAMPLE LTD", "50.00"], [2.days.ago.to_date, "POS", "IMAGINARY TEA", "-3.50"])
    import = owner.file_imports.sole
    assert_redirected_to file_import_url(import)
    follow_redirect!
    assert_select "strong", "IMAGINARY TEA"
    assert_select ".klods-alert--success", /nothing is missing/
    assert_equal 0, owner.movements.count

    patch file_import_url(import), params: {account: {name: "UK", kind: "current"}}
    account = owner.accounts.money.sole
    assert_redirected_to account_url(account)
    follow_redirect!
    assert_select "[role=status]", "Added 2 payments."
    assert_select "p", /balance matches the bank's/
    assert_select ".klods-alert--warning", count: 0

    get file_import_url(import)
    assert_redirected_to account_url(account)
  end

  test "a file for an account that's been here before" do
    payment = [2.days.ago.to_date, "POS", "IMAGINARY TEA", "-3.50"]
    start_import(payment).open_account(name: "UK", kind: "current")
    upload natwest_file(payment)
    follow_redirect!
    assert_select "h2", "It's for UK"
    assert_select "li", /already have all of them/

    patch file_import_url(owner.file_imports.waiting.sole)
    follow_redirect!
    assert_select "[role=status]", "Nothing new in that file."
  end

  test "problems are explained, and nothing is kept" do
    [["", /Choose a file/], [Rack::Test::UploadedFile.new(StringIO.new("hello"), "text/csv", original_filename: "a.csv"), /doesn't look like/]].each do |statement, message|
      post file_imports_url, params: {statement:}
      assert_response :unprocessable_content
      assert_select "[role=alert]", message
    end
    assert_equal 0, FileImport.count
  end

  test "missing payments are pointed out, before and after" do
    days = [5, 4, 3].map { |days| days.days.ago.to_date }
    contents = natwest_file([days[0], "POS", "ONE", "-1.00"], [days[1], "POS", "TWO", "-2.00"], [days[2], "POS", "THREE", "-3.00"])
    upload contents.lines.reject { |line| line.include?("TWO") }.join
    follow_redirect!
    assert_select ".klods-alert--warning li", /2.00 GBP less/

    patch file_import_url(owner.file_imports.sole), params: {account: {name: "UK", kind: "current"}}
    follow_redirect!
    assert_select ".klods-alert--warning", /don't follow on/
  end

  test "problems with the account, and forgetting the file" do
    import = start_import([2.days.ago.to_date, "POS", "IMAGINARY TEA", "-3.50"])
    [{account: {name: "", kind: "current"}}, {account: {name: "UK", kind: "spending"}}, {account_id: "0"}, {}].each do |params|
      patch file_import_url(import), params: params
      assert_response :unprocessable_content
    end
    assert_equal 0, owner.accounts.money.count

    delete file_import_url(import)
    assert_redirected_to accounts_url
    assert_equal 0, FileImport.count
  end

  test "the file's name stays out of the logs" do
    log = StringIO.new
    Rails.logger.broadcast_to(logger = ActiveSupport::Logger.new(log))
    upload natwest_file([Date.current, "POS", "IMAGINARY TEA", "-3.50"])
    assert_match "[FILTERED]", log.string
    assert_no_match(/secret-name|IMAGINARY/, log.string)
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  private

  def upload(contents)
    post file_imports_url, params: {statement: Rack::Test::UploadedFile.new(StringIO.new(contents), "text/csv", original_filename: "secret-name.csv")}
  end
end
