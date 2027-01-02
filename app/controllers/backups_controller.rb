class BackupsController < ApplicationController
  # How many of the latest ones the page lists.
  SHOWN = 10

  def index
    @storage = BackupStorage.current
    @last_good = Backup.worked.newest_first.first
    @backups = Backup.newest_first.limit(SHOWN).to_a
  end

  def create
    backup = Backup.make
    message = backup.failed? ? {alert: "That backup didn't work. #{backup.error}"} : {notice: "Backed up."}
    redirect_to backups_path, status: :see_other, **message
  end
end
