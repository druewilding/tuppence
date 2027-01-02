require "application_system_test_case"

class ModalTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup do
    @account = add_account
    add_movement("spending", "45", account: @account, description: "Harbour Café")
    sign_in_browser
  end

  test "a payment opens on top of the page, which shows itself again once it's changed" do
    visit account_url(@account)
    open_payment "Harbour Café"
    within("dialog") do
      fill_in "How much?", with: "lots"
      click_on "Save"
      assert_selector ".klods-error"
      fill_in "How much?", with: "50"
      fill_in "What was it?", with: "Harbour Kiosk"
      click_on "Save"
    end
    assert_text "Saved Harbour Kiosk."
    assert_no_selector "dialog"
    assert_current_path account_path(@account)
    assert_selector ".klods-list", text: "-50.00kr"

    open_payment "Harbour Kiosk"
    within("dialog") { accept_confirm { click_on "Delete Harbour Kiosk" } }
    assert_text "Deleted Harbour Kiosk."
    assert_no_selector "dialog"
    assert_current_path account_path(@account)
    assert_no_browser_problems(except: /422/)
    assert_ledger_balances
  end

  test "a note is saved with a payment, and shows under it" do
    on_a_phone do
      visit account_url(@account)
      open_payment "Harbour Café"
      within("dialog") do
        fill_in "Note", with: "Dinner by the water.\n#{"Cake" * 20}"
        click_on "Save"
      end
      assert_text "Saved Harbour Café."
      assert_selector ".money-row__note", text: /Dinner by the water. CakeCake/
      assert_no_sideways_scrolling
      open_payment "Harbour Café"
      assert_field "Note", with: "Dinner by the water.\n#{"Cake" * 20}"
    end
    assert_no_browser_problems
  end

  test "adding money goes back to the account it was added from" do
    visit account_url(@account)
    click_on "Add money in"
    within("dialog") do
      assert_selector "h2", text: "Money in"
      assert_select "Into which account?", selected: "Everyday (DKK)"
      fill_in "How much?", with: "lots"
      fill_in "What was it?", with: "Found in a coat"
      click_on "Add"
      assert_selector ".klods-error"
      fill_in "How much?", with: "20"
      click_on "Add"
    end
    assert_text "Added Found in a coat."
    assert_no_selector "dialog"
    assert_current_path account_path(@account)
    assert_selector ".klods-list", text: "+20.00kr"

    # It takes two accounts, so this leads to adding another.
    click_on "Move money"
    assert_text "You need two accounts to move money between them."
    assert_current_path new_account_path
    assert_no_browser_problems(except: /422/)
    assert_ledger_balances
  end

  test "it closes without changing anything, and opens again" do
    visit movements_url
    open_payment "Harbour Café"
    within("dialog") { click_on "Close" }
    assert_no_selector "dialog"
    open_payment "Harbour Café"
    within("dialog") do
      fill_in "How much?", with: "50"
      click_on "Cancel"
    end
    assert_no_selector "dialog"
    open_payment "Harbour Café"
    assert_field "How much?", with: "45.00"
    find("dialog").send_keys(:escape)
    assert_no_selector "dialog"
    assert_no_browser_problems
  end

  test "it isn't empty if the pointer rested on the link first" do
    visit movements_url
    find(".klods-list a", text: "Harbour Café").hover
    # Longer than Turbo waits before it fetches a page early.
    sleep 0.3
    open_payment "Harbour Café"
  end

  test "the news about it stays in sight for a moment, wherever the page is scrolled to" do
    30.times { |day| add_movement("spending", "5", account: @account, description: "Tea #{day}", date: Date.current) }
    in_sight = -> { page.evaluate_script("(() => { const box = document.querySelector('.klods-toast').getBoundingClientRect(); return box.top >= 0 && box.bottom <= document.querySelector('.klods-bottom-nav').getBoundingClientRect().top })()") }
    on_a_phone do
      visit account_url(@account)
      open_payment "Tea 9"
      place = page.evaluate_script("scrollY")
      assert_operator place, :>, 500
      within("dialog") { click_on "Save" }
      assert_selector ".klods-toast", text: "Saved Tea 9."
      assert in_sight.call
      assert_in_delta place, page.evaluate_script("scrollY"), 5
      assert_no_selector ".klods-toast", wait: 8
      open_payment "Tea 9"
      within("dialog") { click_on "Save" }
      click_on "Dismiss"
      assert_no_selector ".klods-toast", wait: 1
    end
    assert_no_browser_problems
  end

  test "a tap beside it closes it, unless something was typed" do
    visit movements_url
    open_payment "Harbour Café"
    tap_beside
    assert_no_selector "dialog"
    open_payment "Harbour Café"
    fill_in "How much?", with: "50"
    tap_beside
    assert_field "How much?", with: "50"
  end

  test "it fits on a phone" do
    on_a_phone do
      visit movements_url
      open_payment "Harbour Café"
      assert_no_sideways_scrolling
      assert page.evaluate_script("(() => { const body = document.querySelector('.klods-modal__body'); return body.scrollWidth <= body.clientWidth })()")
    end
  end

  test "signing in comes first if the owner isn't any more" do
    visit movements_url
    page.driver.browser.manage.delete_all_cookies
    find("a", text: "Harbour Café").click
    assert_current_path sign_in_path
    assert_no_selector "dialog"
  end

  private

  def open_payment(name)
    find(".klods-list a", text: name).click
    assert_selector "dialog h2", text: "Change #{name}"
  end

  def tap_beside = page.driver.browser.action.move_to_location(5, 5).click.perform
end
