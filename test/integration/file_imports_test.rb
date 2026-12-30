require "test_helper"

class FileImportsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include NatwestHelpers
  include ActiveJob::TestHelper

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
    # Pressing the button twice does nothing more.
    patch file_import_url(import), params: {account: {name: "UK again", kind: "current"}}
    assert_redirected_to account_url(account)
    follow_redirect!
    assert_select "[role=status]", /Adding 2 payments/

    perform_enqueued_jobs
    get account_url(account)
    assert_select "p", /I added 2 payments/
    assert_select "p", /balance matches the bank's/
    assert_select ".klods-alert--warning", count: 0

    get file_import_url(import)
    assert_redirected_to account_url(account)
  end

  test "a file for an account that's been here before" do
    payment = [2.days.ago.to_date, "POS", "IMAGINARY TEA", "-3.50"]
    perform_enqueued_jobs { start_import(payment).open_account(name: "UK", kind: "current") }
    upload natwest_file(payment)
    follow_redirect!
    assert_select "h2", "It's for UK"
    assert_select "li", /already have all of them/

    perform_enqueued_jobs { patch file_import_url(owner.file_imports.waiting.sole) }
    follow_redirect!
    assert_select "p", /nothing new/
  end

  test "the home page says when it's time for another file, and where to get it" do
    perform_enqueued_jobs { start_import([Date.current, "POS", "IMAGINARY TEA", "-3.50"]).open_account(name: "UK", kind: "current") }
    start = 3.days.ago.to_date.to_fs(:day)
    natwest = "a[href='https://www.onlinebanking.natwest.com/login'][target=_blank][rel~=noopener]"
    get root_url
    assert_select natwest, false
    get new_file_import_url
    assert_select natwest
    assert_select "li", /UK:\s*from #{start}/

    travel 7.days
    sign_in_as_owner
    get root_url
    assert_select "[role=note]" do
      assert_select natwest
      assert_select "li", /UK:\s*from #{start}/
      assert_select "a[href='#{new_file_import_path}']"
    end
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
    assert_select ".klods-alert--warning li", /£2.00 less/

    perform_enqueued_jobs { patch file_import_url(owner.file_imports.sole), params: {account: {name: "UK", kind: "current"}} }
    account = owner.accounts.money.sole
    get account_url(account)
    assert_select ".klods-alert--warning li", /between/
    assert_select "p", /missing payments below/

    perform_enqueued_jobs { FileImport.start(user: owner, contents:).use_account }
    get account_url(account)
    assert_select ".klods-alert--warning", count: 0
    assert_select "p", /balance matches the bank's/
  end

  test "a file that wasn't finished can be tried again or forgotten" do
    import = start_import([2.days.ago.to_date, "POS", "IMAGINARY TEA", "-3.50"])
    account = import.open_account(name: "UK", kind: "current")
    import.update!(importing_since: nil, import_token: nil, problem: "Something went wrong at my end.")

    get account_url(account)
    assert_select "[role=alert]", /didn't finish/
    get file_import_url(import)
    assert_select "button", "Add to UK"
    delete file_import_url(import)
    assert_redirected_to account_url(account)
  end

  test "an account that isn't recognised can still be chosen" do
    payment = [2.days.ago.to_date, "POS", "IMAGINARY TEA", "-3.50"]
    start_import(payment, number: "1").open_account(name: "UK", kind: "current")
    get file_import_url(start_import(payment, number: "2"))
    assert_select "h2", /don't recognise/
    assert_select "form[data-turbo-confirm] option", /UK/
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
