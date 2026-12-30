# Adds the payments in a file, and remembers how it went. The token says which try this is, in case there's been another.
class FileImportJob < ActiveJob::Base
  def perform(id, token)
    this_try = FileImport.where(id:, import_token: token)
    file_import = this_try.first
    return unless file_import

    FileAdder.new(file_import, file_import.account).call
  rescue FileAdder::Replaced
    # Whatever replaced it says how things are now.
  rescue FileAdder::Failed => error
    this_try.update_all(problem: error.message)
  rescue => error
    # Only what kind of problem it was, since the rest could be about the owner's money.
    logger.error("Adding a file failed: #{error.class}\n#{error.backtrace&.first(10)&.join("\n")}")
    this_try&.update_all(problem: "Something went wrong at my end.")
  ensure
    this_try&.update_all(importing_since: nil, import_token: nil)
  end
end
