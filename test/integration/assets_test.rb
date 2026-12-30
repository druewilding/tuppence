require "test_helper"

class AssetsTest < ActiveSupport::TestCase
  # Kamal mixes the last version's files into public/assets, so a list in there could be the wrong one.
  test "the list of the latest assets isn't kept with them" do
    manifest = Rails.application.assets_manifest
    assert_equal Rails.root.join("config/assets-manifest.json").to_s, manifest.path
    assert_equal Rails.public_path.join("assets").to_s, manifest.directory
  end
end
