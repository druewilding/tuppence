require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as_owner }

  test "shows the home page in the klods layout" do
    get root_url

    assert_response :success
    assert_select "title", text: "Tuppence"
    assert_select "h1#hello"
    assert_select "header.klods-header"
    assert_select "main.klods-content"
    assert_select "footer.klods-footer"
  end

  test "loads nothing from other sites" do
    get root_url

    assert_no_match %r{(src|href)="(https?:)?//}, response.body
    assert_no_match(/https?:/, css_select("script[type=importmap]").text)
  end

  test "only allows the browser to load things from Tuppence" do
    get root_url

    policy = response.headers["Content-Security-Policy"]
    assert_includes policy, "default-src 'none'"
    assert_match(/script-src 'self' 'nonce-[^']+'(;|$)/, policy)
    assert_match(/style-src 'self' 'nonce-[^']+'(;|$)/, policy)
    assert_no_match(/unsafe|https:|\*/, policy)
  end

  test "each response gets its own nonce" do
    nonces = 2.times.map do
      get root_url
      response.headers["Content-Security-Policy"][/nonce-([^']+)/, 1]
    end

    assert_not_equal(*nonces)
  end
end
