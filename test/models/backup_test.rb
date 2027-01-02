require "test_helper"

class BackupTest < ActiveSupport::TestCase
  include BackupHelpers

  # The copy is made through another connection, which can't see inside a test's transaction.
  self.use_transactional_tests = false
  teardown do
    Backup.delete_all
    User.destroy_all
  end

  test "a backup opens with the owner's secret key, and has everything in it" do
    User.create!(passkey_handle: "findable")
    sent = nil
    storage = lambda do |request|
      sent = {**request.params.slice(:bucket, :key, :content_md5), contents: request.params[:body].read, host: request.client.config.endpoint.host, region: request.client.config.region, attempts: request.client.config.max_attempts}
      {}
    end

    with_keys do |public_key, secret_key|
      backup = with_backups(storage:, backup_public_key: public_key) { Backup.make }

      assert_not backup.failed?, backup.error
      assert_equal ["example-backups", backup.name], sent.values_at(:bucket, :key)
      assert_match(/\Atuppence-\d{4}-\d\d-\d\d-\d{6}-v#{Regexp.escape(Rails.configuration.x.version)}-\h{6}\.sqlite3\.age\z/, backup.name)
      assert_equal ["s3.eu-central-003.backblazeb2.com", "eu-central-003"], sent.values_at(:host, :region)
      assert_equal 1, sent[:attempts], "trying again could outlast the proxy"
      assert_equal sent[:contents].bytesize, backup.bytes
      assert_equal OpenSSL::Digest::MD5.base64digest(sent[:contents]), sent[:content_md5]
      assert_not_includes sent[:contents], "SQLite format"
      assert_equal ["findable"], restore(sent[:contents], secret_key).execute("SELECT passkey_handle FROM users").flatten
    end
  end

  test "nothing readable is left behind" do
    with_keys do |public_key, _|
      Dir.mktmpdir do |folder|
        before = ENV["TMPDIR"]
        ENV["TMPDIR"] = folder
        used = nil
        with_backups(backup_public_key: public_key, storage: ->(_) { (used = Dir.children(folder)) && {} }) { Backup.make }

        assert_equal 1, used.size
        assert_empty Dir.children(folder)
      ensure
        ENV["TMPDIR"] = before
      end
    end
  end

  test "when the storage says no, the backup says why" do
    with_keys do |public_key, _|
      backup = with_backups(backup_public_key: public_key, storage: ->(_) { "AccessDenied" }) { Backup.make }

      assert backup.failed?
      assert_match(/storage didn't take the backup/, backup.error)
      assert_nil backup.name
    end
  end

  test "nothing is sent if it can't be encrypted" do
    skip "Install age 1.4 or later to run this" unless system("age", "--version", out: File::NULL, err: File::NULL)
    sent = []
    backup = with_backups(storage: ->(request) { sent.push(request) && {} }) { Backup.make }

    assert_match(/couldn't encrypt/, backup.error)
    assert_empty sent
  end

  test "one is due each night, from three in the owner's time zone" do
    Time.use_zone("Europe/Copenhagen") do
      with_backups do
        travel_to Time.zone.local(2026, 12, 29, 12)
        assert Backup.due?
        Backup.create!(name: "midday")
        assert_not Backup.due?

        travel_to Time.zone.local(2026, 12, 30, 2, 59)
        assert_not Backup.due?
        travel_to Time.zone.local(2026, 12, 30, 3, 7)
        assert Backup.due?
        Backup.create!(error: "No luck")
        assert Backup.due?, "a failed backup should be tried again"
        Backup.create!(name: "second try")
        assert_not Backup.due?
      end
    end
  end

  test "none is due, and nothing is wrong, until backups are set up" do
    assert_not Backup.due?
    assert_not Backup.trouble?
    assert_no_difference("Backup.count") { NightlyBackupJob.perform_now }
  end

  test "missing, late and half set up backups are trouble" do
    with_backups(backup_bucket: "") { assert Backup.trouble? }
    with_backups do
      assert Backup.trouble?, "there's never been one"
      Backup.create!(name: "good")
      assert_not Backup.trouble?
      travel 37.hours
      assert Backup.trouble?
    end
  end

  test "a failure is only trouble until there's a good one for that night" do
    with_backups do
      travel_to Time.zone.local(2026, 12, 29, 3, 7)
      Backup.create!(name: "good")
      travel_to Time.zone.local(2026, 12, 29, 10)
      Backup.create!(error: "No luck by hand")
      assert_not Backup.trouble?

      travel_to Time.zone.local(2026, 12, 30, 3, 7)
      Backup.create!(error: "No luck at night")
      assert Backup.trouble?
      assert Backup.due?, "it promises to try again"
      Backup.create!(name: "good again")
      assert_not Backup.trouble?
    end
  end

  test "old records are forgotten" do
    old = Backup.create!(name: "old", created_at: 91.days.ago)
    Backup.make
    assert_not Backup.exists?(old.id)
  end

  private

  def restore(contents, secret_key)
    folder = Dir.mktmpdir
    locked, opened = %w[locked opened].map { |name| File.join(folder, name) }
    File.binwrite(locked, contents)
    output, status = Open3.capture2e("age", "-d", "-i", secret_key, "-o", opened, locked)
    assert status.success?, output
    SQLite3::Database.new(opened)
  end
end
