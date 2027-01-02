require "open3"

# One attempt at copying the database to storage somewhere else, and how it went.
#
# The copy is encrypted before it leaves, with a key that can only lock. The key that opens it is the owner's, and
# never comes near the server. docs/BACKUPS.md explains how to set backups up and how to restore one.
class Backup < ApplicationRecord
  class Failed < StandardError; end

  HOUR = 3
  LATE_AFTER = 36.hours
  REMEMBERED_FOR = 90.days

  scope :worked, -> { where(error: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  class << self
    # Whether there's been no good backup since the last 3 in the morning.
    def due?
      return false unless BackupStorage.current.ready?

      last_night = Time.current.change(hour: HOUR)
      last_night -= 1.day if last_night.future?
      worked.where(created_at: last_night..).none?
    end

    # Whether the owner should have a look: backups are half set up, there's never been a good one, or the good ones
    # have stopped. It's only true while one is due, so the timer is always trying again.
    def trouble?
      storage = BackupStorage.current
      return !storage.unused? unless storage.ready?

      last_good = worked.newest_first.first
      return true if last_good.nil? || last_good.created_at < LATE_AFTER.ago

      due? && newest_first.first.failed?
    end

    # Always returns a backup, which says if it failed.
    def make
      where(created_at: ...REMEMBERED_FOR.ago).delete_all
      name = new_name
      create!(name:, bytes: send_copy(name))
    rescue Failed => error
      logger.error("Backup failed: #{error.message}")
      create!(error: error.message.truncate(500))
    end

    private

    # It says which version made it, as it has to be restored to that one or a newer one. The list of backups is in the database, so
    # the name may be all there is to go by.
    def new_name
      "tuppence-#{Time.now.utc.strftime("%Y-%m-%d-%H%M%S")}-v#{Rails.configuration.x.version}-#{SecureRandom.hex(3)}.sqlite3.age"
    end

    def send_copy(name)
      storage = BackupStorage.current
      raise Failed, storage.problem unless storage.ready?

      # Only this user can read what's in here, and it's deleted at the end.
      Dir.mktmpdir("tuppence-backup") do |folder|
        copy = File.join(folder, "copy.sqlite3")
        locked = File.join(folder, name)
        copy_database(copy)
        lock(copy, locked, storage.public_key)
        storage.upload(locked, name)
        File.size(locked)
      end
    rescue SystemCallError => error
      raise Failed, "I couldn't make the copy: #{error.message}"
    end

    # SQLite makes the copy itself, so it's complete even if something is being saved at the time.
    def copy_database(copy)
      with_database(File.expand_path(connection_db_config.database, Rails.root)) { |live| live.execute("VACUUM INTO ?", [copy]) }
      check = with_database(copy) { |database| database.get_first_value("PRAGMA integrity_check") }
      raise Failed, "The copy of the database is damaged, so I didn't send it: #{check}" unless check == "ok"
    rescue SQLite3::Exception => error
      raise Failed, "I couldn't copy the database: #{error.message}"
    end

    def with_database(path)
      database = SQLite3::Database.new(path, readonly: true)
      database.busy_timeout = 5000
      yield database
    ensure
      database&.close
    end

    def lock(copy, locked, public_key)
      output, status = Open3.capture2e("age", "-r", public_key, "-o", locked, copy)
      raise Failed, "I couldn't encrypt the copy, so I didn't send it: #{output.lines.first&.strip}" unless status.success?
    rescue Errno::ENOENT
      raise Failed, "I need age to encrypt backups, and it isn't installed."
    end
  end

  def failed? = error.present?
end
