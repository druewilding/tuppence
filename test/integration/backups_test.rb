require "test_helper"
require "fugit"

class BackupsTest < ActionDispatch::IntegrationTest
  include BackupHelpers

  setup { sign_in_as_owner }

  test "the page says when backups aren't set up, and home doesn't nag" do
    get backups_url
    assert_select "[role=note]", text: /not making backups yet/
    assert_select ".klods-empty-state .mascot--sad"
    assert_select "form[action='#{backups_path}']", count: 0

    get root_url
    assert_select "a[href='#{backups_path}']", text: "See what's going on", count: 0
  end

  test "the page shows how the latest backups went" do
    freeze_time
    with_backups do
      Backup.create!(name: "tuppence-example.sqlite3.age", bytes: 2048, created_at: 2.hours.ago)
      get backups_url
      assert_select ".klods-empty-state .mascot--sad", 0
      assert_select ".klods-empty-state:has(.mascot--happy)", text: /All safe!\s+My last good backup was about 2 hours ago/
      assert_select "h2", text: "Latest backups"
      assert_select "li small", text: "tuppence-example.sqlite3.age"
      assert_select "li .backup-result", text: /Success\s+2 KB/
      assert_select "li strong", text: 2.hours.ago.strftime("%a %-d %b %Y, %H:%M")

      travel 1.day
      Backup.create!(error: "No <b>luck</b>")
      get backups_url
      assert_select ".klods-empty-state:has(.mascot--sad) .klods-alert--danger", text: /last good backup was 1 day ago. I try again every hour/
      assert_select "li", text: /No <b>luck/
      assert_select "li .backup-result", text: "Failed"
    end
  end

  test "the page says when it only lists the latest backups" do
    with_backups do
      11.times { |hours| Backup.create!(name: "tuppence-#{hours}.sqlite3.age", bytes: 2048, created_at: hours.hours.ago) }
      get backups_url
      assert_select "h2", text: "Latest 10 backups"
      assert_select "li .backup-result", 10
      assert_select "li small", text: "tuppence-10.sqlite3.age", count: 0
    end
  end

  test "home warns when something's wrong" do
    with_backups(backup_bucket: "") do
      get root_url
      assert_select "a[href='#{backups_path}']", text: "See what's going on"
    end
  end

  test "a backup can be made by hand, and says if it didn't work" do
    with_backups(backup_bucket: "") do
      post backups_url
      assert_redirected_to backups_url
      follow_redirect!
      assert_select "[role=alert]", text: /TUPPENCE_BACKUP_BUCKET/
    end
  end

  test "the page is sad when the settings aren't finished, and says what's missing" do
    with_backups(backup_bucket: "") do
      get backups_url
      assert_select ".klods-empty-state .mascot--sad"
      assert_select ".klods-empty-state [role=note]", text: /TUPPENCE_BACKUP_BUCKET/
    end
  end

  test "the timer runs a job that exists" do
    tasks = Rails.application.config_for(:recurring, env: "production")
    tasks.each_value do |task|
      assert_operator task[:class].constantize, :<, ActiveJob::Base
      assert Fugit.parse(task[:schedule])
    end
  end
end
