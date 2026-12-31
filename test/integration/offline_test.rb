require "test_helper"

class OfflineTest < ActionDispatch::IntegrationTest
  WORKER = Rails.public_path.join("service-worker.js").read

  test "browsers fetch the offline page again whenever it changes" do
    files = WORKER[/^const FILES = .*/].scan(%r{/[\w.-]+}) | WORKER[/^const PAGE = .*/].scan(%r{/[\w.-]+})
    assert_equal %w[/icon.svg /nunito.woff2 /offline.html], files.sort

    digest = Digest::SHA256.hexdigest(files.sort.map { |file| Rails.public_path.join(file.delete_prefix("/")).binread }.join).first(12)
    assert_includes WORKER, %(const KEPT = "offline-#{digest}"), "Change KEPT in public/service-worker.js to this"
  end

  test "only the owner's browser gets it ready" do
    owner
    get root_url
    assert_select "meta[name=service-worker]", 0

    sign_in_as_owner
    get root_url
    assert_select "meta[name=service-worker][content='/service-worker.js']"
  end
end
