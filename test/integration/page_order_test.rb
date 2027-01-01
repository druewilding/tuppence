require "test_helper"

# Every page starts the same way: its title, a line about it, any explanation or help, what the owner can do, and then what's there.
class PageOrderTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BackupHelpers

  ORDER = {"h1" => 0, ".klods-details" => 1, ".klods-button" => 2, ".klods-list, .klods-table-wrap, .klods-empty-state" => 3}.freeze

  test "pages start with their title, then help, then buttons, then everything else" do
    sign_in_as_owner
    account = add_account
    unseen = owner.accounts.create!(kind: "unseen", name: "Elsewhere")
    food = owner.accounts.categories.find_by!(name: "Groceries")
    add_movement("spending", "10", account:, description: "Example Shop")
    add_movement("spending", "10", account:, category_id: unseen.id)
    owner.expected_payments.create!(name: "Snack", amount: "5", account:, category: food, paid_on: Date.current)
    owner.category_rules.new(words: "nothing yet", category: food).change({})
    make_token

    with_backups do
      owner.buckets.create!(name: "Holiday")
      [buckets_path, bucket_path(owner.buckets.sole), accounts_path, categories_path, shops_path, trends_path, expected_payments_path, rules_path, transfers_path, to_sort_index_path, movements_path,
        connect_path, backups_path, settings_path, security_path, unseen_account_path(unseen)].each do |path|
        get path
        assert_response :success
        section = css_select("main section").first
        # A button that's part of what's there doesn't count, nor does the one that replaces an empty list.
        order = section.css(ORDER.keys.join(", ")).reject { |part| part.ancestors(".klods-list, .klods-empty-state, .klods-details, .klods-pagination, .to-sort__more").any? }
          .map { |part| ORDER.find { |selector, _| part.matches?(selector) }.last }
        assert_equal order.sort, order, "#{path} is in a different order"
        assert_operator order.size, :>, 1, path
      end
    end
  end
end
