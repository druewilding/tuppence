require "aws-sdk-s3"
require "open3"

# Pretends that backups are set up, with storage that only exists in the test.
module BackupHelpers
  SETTINGS = {
    backup_public_key: "age1pq1example",
    backup_endpoint: "s3.eu-central-003.backblazeb2.com",
    backup_region: "",
    backup_bucket: "example-backups",
    backup_storage_key_id: "example-id",
    backup_storage_secret: "example-secret"
  }.freeze

  # Runs the block with these settings. Give it a `storage`, which is called with what's sent, to answer uploads.
  def with_backups(storage: ->(_) { {} }, **changes)
    settings = Rails.configuration.x.tuppence
    Rails.configuration.x.tuppence = ActiveSupport::OrderedOptions.new.merge!(settings.to_h).merge!(SETTINGS).merge!(changes)
    Aws.config[:s3] = {stub_responses: {put_object: storage}}
    yield
  ensure
    Rails.configuration.x.tuppence = settings
    Aws.config.delete(:s3)
  end

  # A real pair of keys, in a folder that's gone afterwards. Gives the public key and the secret key's file.
  def with_keys
    skip "Install age 1.4 or later to run this" unless system("age", "--version", out: File::NULL, err: File::NULL)

    Dir.mktmpdir do |folder|
      secret = File.join(folder, "key.txt")
      _, status = Open3.capture2e("age-keygen", "-o", secret)
      assert status.success?
      public_key, = Open3.capture2("age-keygen", "-y", secret)
      yield public_key.strip, secret
    end
  end
end
