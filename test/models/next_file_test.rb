require "test_helper"

class NextFileTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include NatwestHelpers
  include ActiveJob::TestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 30, 12)
    @account = bring_in([Date.new(2026, 12, 28), "POS", "IMAGINARY TEA", "-3.50"])
  end

  test "it's due a week after the last file, with a few days of overlap" do
    travel 6.days
    assert_not_predicate next_file, :due?
    travel 1.day
    assert_predicate next_file, :due?
    assert_equal [@account, Date.new(2026, 12, 25)], [next_file.account, next_file.from]
  end

  test "a file without anything new still counts" do
    travel 8.days
    bring_in([Date.new(2026, 12, 28), "POS", "IMAGINARY TEA", "-3.50"])
    assert_not_predicate next_file, :due?
    travel 7.days
    assert_predicate next_file, :due?
  end

  test "an older file doesn't change what's needed next" do
    travel 8.days
    bring_in([Date.new(2026, 11, 3), "POS", "IMAGINARY CAKE", "-4.00"])
    assert_predicate next_file, :due?
    assert_equal Date.new(2026, 12, 25), next_file.from
  end

  test "not while one is being added, or once it's closed or connected to its bank" do
    travel 8.days
    import = start_import([Date.new(2027, 1, 5), "POS", "IMAGINARY TEA", "-3.50"])
    import.use_account
    assert_not_predicate next_file, :due?
    import.reload.destroy!

    @account.update_columns(closed_on: Date.current)
    assert_empty NextFile.all(owner)
    @account.update_columns(closed_on: nil)
    connection = owner.bank_connections.create!(bank_name: "Example Bank", country: "DK", valid_until: 90.days.from_now, session_id: "session")
    connection.bank_accounts.create!(account: @account, uid: "uid", identification_hash: "hash", currency: "GBP", label: "Example", kind: "current")
    assert_empty NextFile.all(owner)
  end

  test "accounts without files, and other people's, aren't in it" do
    add_account("Other", currency: "GBP")
    assert_equal [@account], NextFile.all(owner).map(&:account)
  end

  private

  def bring_in(payment)
    import = start_import(payment)
    perform_enqueued_jobs { import.known_account ? import.use_account : import.open_account(name: "UK", kind: "current") }
    import.reload.account
  end

  def next_file = NextFile.all(owner).sole
end
