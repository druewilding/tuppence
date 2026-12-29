require "test_helper"

class BackupStorageTest < ActiveSupport::TestCase
  include BackupHelpers

  test "it says which settings are missing" do
    assert BackupStorage.current.unused?
    with_backups { assert_nil BackupStorage.current.problem }
    with_backups(backup_bucket: "", backup_storage_secret: "") do
      assert_not BackupStorage.current.unused?
      assert_equal "These settings are missing: TUPPENCE_BACKUP_BUCKET and TUPPENCE_BACKUP_STORAGE_SECRET.", BackupStorage.current.problem
    end
  end

  test "it refuses the wrong key without repeating it" do
    {"AGE-SECRET-KEY-PQ-1ABC" => /your secret key/, "age1abc" => /1\.4 or later/, "age1pq1 -o /etc/x" => /1\.4 or later/}.each do |key, message|
      with_backups(backup_public_key: key) do
        assert_match message, BackupStorage.current.problem
        assert_not_includes BackupStorage.current.problem, key
      end
    end
  end

  test "it needs a region if the endpoint doesn't have one" do
    %w[https://storage.example.com https://s3.example.com https://s3.home.example.com s3.amazonaws.com].each do |backup_endpoint|
      with_backups(backup_endpoint:) { assert_match(/BACKUP_REGION/, BackupStorage.current.problem, backup_endpoint) }
    end
    %w[https://s3.eu-central-003.backblazeb2.com s3.us-gov-west-1.amazonaws.com].each do |backup_endpoint|
      with_backups(backup_endpoint:) { assert BackupStorage.current.ready?, backup_endpoint }
    end
    with_backups(backup_endpoint: "https://storage.example.com", backup_region: "here") { assert BackupStorage.current.ready? }
  end
end
