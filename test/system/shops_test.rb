require "application_system_test_case"

class ShopsSystemTest < ApplicationSystemTestCase
  include LedgerHelpers
  include BankHelpers

  setup do
    account = add_account
    22.times { |number| 2.times { add_movement("spending", "10", account:, description: "Shop #{("a".ord + number).chr}") } }
    ["FOETEX", "F?TEX City", "Kim Example"].each { |description| add_movement("spending", "99", account:, description:) }
    sign_in_browser
  end

  test "finding a shop, even with a garbled name, and looking at its payments" do
    visit root_url
    within("aside") { click_on "Shops" }
    assert_selector ".klods-list > li", count: 20
    fill_in "Find a shop or person", with: "føtex"
    assert_selector ".klods-list > li", count: 2
    assert_text "FOETEX"
    assert_text "F?TEX City"
    assert_no_selector "summary", text: "Show the other"

    fill_in "Find a shop or person", with: "F?TEX City"
    assert_selector ".klods-list > li", count: 1
    assert_text "F?TEX City"

    fill_in "Find a shop or person", with: "nowhere"
    assert_text "I can't find “nowhere” here."
    assert_no_selector ".klods-list > li"
    fill_in "Find a shop or person", with: ""
    assert_selector ".klods-list > li", count: 20
    assert_no_text "I can't find"

    fill_in "Find a shop or person", with: "kim"
    click_on "Kim Example"
    assert_selector "h1", text: "Kim Example"
    find(".day a").click
    within("dialog") { click_on "See every payment to this shop or person" }
    assert_no_selector "dialog[open]"
    assert_selector "h1", text: "Kim Example"
    assert_no_browser_problems
  end

  test "payments that the owner has named have a page of their own" do
    account = Account.money.first
    {"Example Cloud" => "90", "Føtex gift <b>card</b>" => "45", nil => "12"}.each do |own, amount|
      payment = add_movement("spending", amount, account:, description: "Online Payment")
      account.bank_transactions.create!(source: "example", date: payment.date, minor_units: -Integer(amount) * 100, details: bank_payment("-#{amount}", "Online Payment"), movement: payment)
      payment.give_own_name(own) if own
    end
    on_a_phone do
      visit shops_url
      {"online payment" => 3, "føtex gift" => 1, "example cloud" => 1, "online payment example" => 1}.each do |words, count|
        fill_in "Find a shop or person", with: words
        assert_selector ".klods-list > li", count:
      end
      assert_text "Once in 12 months · Online Payment"
      assert_no_sideways_scrolling
      click_on "Example Cloud"
      assert_selector "h1", text: "Example Cloud"
      assert_text "Your bank calls it “Online Payment”."
      assert_text "90.00kr"

      visit shops_url
      fill_in "Find a shop or person", with: "online payment"
      find(".klods-list strong", text: "Online Payment", exact_text: true).click
      assert_text "I've left out what you've given names of your own: Example Cloud, Føtex gift <b>card</b>."
      assert_no_text "90.00kr"
      assert_no_sideways_scrolling
      click_on "Example Cloud"
      assert_selector "h1", text: "Example Cloud"
    end
    assert_no_browser_problems
  end
end
