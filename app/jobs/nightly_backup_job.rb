# Runs every hour (config/recurring.yml), and makes a backup if one is due.
class NightlyBackupJob < ActiveJob::Base
  def perform
    Backup.make if Backup.due?
  end
end
