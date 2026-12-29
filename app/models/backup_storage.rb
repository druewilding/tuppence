# Where backups go: Amazon S3, or anything that works like it, such as Backblaze B2. It all comes from the settings.
#
# This only ever adds files. Deleting old ones is the storage's job, so that someone who broke into the server
# couldn't use Tuppence's own key to get rid of the backups.
class BackupStorage
  NEEDED = %i[backup_public_key backup_endpoint backup_bucket backup_storage_key_id backup_storage_secret].freeze

  def self.current = new(Rails.configuration.x.tuppence)

  def initialize(settings)
    @settings = settings
  end

  def public_key = @settings.backup_public_key

  def unused? = missing == NEEDED

  def ready? = problem.nil?

  # What's wrong with the settings, without repeating them, since the wrong thing may be a secret.
  def problem
    if missing.any?
      "These settings are missing: #{missing.map { |name| "TUPPENCE_#{name.upcase}" }.to_sentence}."
    elsif public_key.start_with?("AGE-SECRET-KEY")
      "TUPPENCE_BACKUP_PUBLIC_KEY is your secret key. Make a new pair, since this one has been on the server, and use the public key."
    elsif !public_key.match?(/\Aage1pq1[0-9a-z]+\z/)
      "TUPPENCE_BACKUP_PUBLIC_KEY should be a public key from age-keygen 1.4 or later, starting with age1pq1."
    elsif region.blank?
      "I can't tell the storage's region from TUPPENCE_BACKUP_ENDPOINT, so set TUPPENCE_BACKUP_REGION."
    end
  end

  def upload(path, name)
    require "aws-sdk-s3"

    File.open(path, "rb") do |file|
      client.put_object(
        bucket: @settings.backup_bucket,
        key: name,
        body: file,
        content_type: "application/octet-stream",
        # The storage checks that what arrived matches. Locked buckets insist on it.
        content_md5: OpenSSL::Digest::MD5.file(path).base64digest
      )
    end
  rescue Aws::Errors::ServiceError, Seahorse::Client::NetworkingError, ArgumentError, URI::InvalidURIError => error
    raise Backup::Failed, "The storage didn't take the backup: #{error.message.presence || error.class}"
  end

  private

  def missing = NEEDED.select { |name| @settings[name].blank? }

  def endpoint
    address = @settings.backup_endpoint
    address.include?("://") ? address : "https://#{address}"
  end

  # Only something shaped like a region counts, such as eu-central-003, since not every address has one.
  def region = @settings.backup_region.presence || endpoint[%r{://s3\.([a-z]+(?:-[a-z]+)+-\d+)\.}, 1]

  def client
    Aws::S3::Client.new(
      endpoint:,
      region:,
      credentials: Aws::Credentials.new(@settings.backup_storage_key_id, @settings.backup_storage_secret),
      force_path_style: true,
      # Not every storage knows Amazon's newer checksums.
      request_checksum_calculation: "when_required",
      response_checksum_validation: "when_required",
      # "Back up now" waits for the answer, and Kamal's proxy gives up after 30 seconds. So there's only one try,
      # and the timer has another go within the hour.
      http_open_timeout: 5,
      http_read_timeout: 15,
      max_attempts: 1
    )
  end
end
