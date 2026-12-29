require "application_system_test_case"

class BackupsSystemTest < ApplicationSystemTestCase
  include BackupHelpers

  setup { sign_in_browser }

  test "backing up from the page" do
    with_keys do |public_key, _|
      with_backups(backup_public_key: public_key) do
        visit backups_url
        assert_text "I haven't made a good backup yet"
        click_on "Back up now"

        assert_text "Backed up."
        assert_text "My last good backup was less than a minute ago"
        assert_no_browser_problems
      end
    end
  end
end
