namespace :tuppence do
  address = lambda do |path|
    host = Rails.configuration.x.tuppence.host
    (host == "localhost") ? "http://localhost:#{ENV.fetch("PORT", 3000)}#{path}" : "https://#{host}#{path}"
  end

  desc "Make a one-time code for claiming a new copy of Tuppence"
  task setup_code: :environment do
    abort "This Tuppence already has an owner. If that's you and you can't sign in, run tuppence:recovery_code." if User.exists?

    puts "Your setup code: #{OneTimeCode.issue_on_server(:setup)}"
    puts "Enter it at #{address["/setup"]} within an hour. It works once."
  end

  desc "Make a backup now"
  task back_up: :environment do
    abort "Backups aren't set up. docs/BACKUPS.md explains how." if BackupStorage.current.unused?

    backup = Backup.make
    abort "The backup didn't work. #{backup.error}" if backup.failed?

    puts "Backed up as #{backup.name}."
  end

  desc "Say which details your banks fill in, without saying what's in them"
  task bank_report: :environment do
    puts BankReport.lines.presence || "Nothing has arrived from a bank yet."
  end

  desc "Make a one-time code for getting back in without a passkey"
  task recovery_code: :environment do
    abort "This Tuppence has no owner yet. Run tuppence:setup_code instead." unless User.exists?

    puts "Your recovery code: #{OneTimeCode.issue_on_server(:recovery)}"
    puts "Enter it at #{address["/recover"]} within an hour. It works once."
  end
end
