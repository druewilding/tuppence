require "test_helper"

class WelcomeTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  test "strangers see what Tuppence is, and nothing about the owner's money" do
    add_movement("spending", "1234.56", account: add_account("Hidden nest egg", starred: true), description: "Secret Shop")
    get root_url

    assert_response :success
    assert_select "h1", "Hello! I'm Tuppence."
    assert_no_match(/nest egg|Secret Shop|1,234/, response.body)
    assert_select "aside, nav.klods-bottom-nav, form", 0
    assert_select "title", WelcomeHelper::TITLE
    assert_select "meta[property='og:title'][content=?]", WelcomeHelper::TITLE
    assert_select "meta[property='og:description'][content=?]", WelcomeHelper::DESCRIPTION
    assert_select "footer a[href='https://www.druewilding.com/']", "Drue Wilding"
    assert_select "footer a[href='https://www.druewilding.com/klods/']", "klods"
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "the owner can sign in from the top, and sees their own page after that" do
    owner
    get root_url
    assert_select "header a[href='#{sign_in_path}']", "Sign in"

    sign_in_as_owner
    get root_url
    assert_select "h1#hello"
    assert_select ".welcome-hero", 0
  end

  test "signing out leads here" do
    sign_in_as_owner
    delete sign_out_path
    assert_redirected_to root_url
    follow_redirect!
    assert_select ".klods-toast", /You're signed out/
    assert_select ".welcome-hero"
  end

  test "a copy without an owner asks for its setup code instead" do
    get root_url
    assert_redirected_to setup_url
  end

  test "every picture is there and described, and every link on the page leads somewhere" do
    owner
    get root_url

    pictures = css_select(".shot source").pluck("srcset") + css_select(".shot img").pluck("src") + css_select("meta[property='og:image']").pluck("content")
    assert_operator pictures.size, :>, 20
    pictures.uniq.each do |address|
      get address
      assert_response :success, address
      assert_match %r{\Aimage/}, response.media_type
    end

    get root_url
    css_select(".shot img").each { |image| assert_predicate image["alt"], :present? }
    css_select("a[href^='#']").each { |link| assert_select link["href"], 1 }
    assert_select "script[src^=http], link[rel=stylesheet][href^=http], img[src^=http]", 0
  end

  test "the commands are the ones in the guides" do
    owner
    get root_url
    guides = ["README.md", "docs/SELF_HOSTING.md"].map { |path| Rails.root.join(path).read }.join.lines.map(&:strip)

    commands = css_select(".get-yours pre").flat_map { |block| block.text.lines.map(&:strip) }
    assert_operator commands.size, :>, 8
    commands.each { |command| assert guides.any? { |line| line.include?(command) }, "#{command} isn't in the guides" }
  end
end
