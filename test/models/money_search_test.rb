require "test_helper"

class MoneySearchTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include BankHelpers

  setup do
    @account = add_account
    @pounds = add_account("Pounds", currency: "GBP")
  end

  test "every word has to be there, in any order and however the bank spelled it" do
    ["FOETEX City", "F?TEX Harbour", "Café Example", "The Yarn Basket"].each { |name| spend "10", name }
    assert_equal ["F?TEX Harbour", "FOETEX City"], found("føtex")
    assert_equal ["FOETEX City"], found("city føtex")
    assert_equal ["Café Example"], found("CAFE")
    assert_equal ["The Yarn Basket"], found("arn")
    assert_empty found("yarn city")
  end

  test "it looks at what the bank said, not only the owner's words" do
    movement = spend("10", "Birthday present")
    details = bank_payment("-10", "Example Toys", remittance_information: ["Order 99123456"])
    @account.bank_transactions.create!(movement:, date: Date.current, minor_units: -1000, details:)
    ["toys", "birthday toys", "99123456"].each { |text| assert_equal ["Birthday present"], found(text) }
    assert_empty found("9912")
    ["99.12", "£9912", "-3456", "9912dkk"].each { |text| assert_empty found(text), text }
  end

  test "payments are found by their notes, beside their names" do
    add_movement("spending", "90", account: @account, description: "Harbour Café", note: "Birthday dinner\nwith Sam")
    ["dinner sam", "café birthday"].each { |text| assert_equal ["Harbour Café"], found(text), text }
    assert_empty found("lunch")
  end

  test "amounts, in or out, however they're written" do
    spend "249.95", "Boots"
    spend "249", "Pounds", account: @pounds
    spend "1249", "Sofa"
    add_movement("income", "249.95", account: @account, description: "Boots back")
    assert_equal ["Boots back", "Pounds", "Boots"], found("249")
    ["249.95", "249,95", "249.95kr", "249.95 DKK", "249.95dkk", "DKK249.95", "-249.95"].each { |text| assert_equal ["Boots back", "Boots"], found(text), text }
    assert_equal ["Pounds"], found("£249")
    assert_equal ["Sofa"], found("1.249")
    assert_empty found("ref249")
  end

  test "shops, categories and accounts, with shops only when they have several payments" do
    2.times { spend "10", "Fun Shop" }
    spend "10", "Fun Fair"
    search = search("fun")
    assert_equal [["Fun Shop"], ["Fun"], 3], [search.shops.map(&:name), search.categories.map(&:name), search.count]
    assert_equal ["Everyday"], search("every").accounts.map(&:name)
    owner.accounts.create!(kind: "unseen", name: "Elsewhere")
    assert_equal ["Elsewhere"], search("elsewhere").unseen_accounts.map(&:name)
    assert search("nowhere").nothing?
  end

  test "a shop that the owner named is found by what the bank says too" do
    3.times do
      payment = spend "10", "Online Payment"
      @account.bank_transactions.create!(source: "example", date: payment.date, minor_units: -10_00, details: bank_payment("-10", "Online Payment"), movement: payment)
      payment.give_own_name("Example Cloud")
    end
    ["online", "cloud", "online payment example cloud"].each { |text| assert_equal ["Example Cloud"], search(text).shops.map(&:name), text }
  end

  test "one letter, or nothing, finds nothing" do
    spend "5", "a"
    ["a", "5", "", nil, "??", "£"].each { |text| assert_not search(text).any?, text.inspect }
    assert_empty found("a")
  end

  test "it never finds someone else's, or starting balances" do
    add_account("Another", starting_balance: "777")
    other = User.create!(passkey_handle: "someone-else")
    add_movement("spending", "777", account: add_account(user: other), user: other, description: "Secret")
    assert_empty found("777")
    assert_empty found("secret")
  end

  private

  def spend(amount, description, account: @account) = add_movement("spending", amount, account:, description:)

  def search(text) = MoneySearch.new(owner, text)

  def found(text) = search(text).movements.map(&:description)
end
