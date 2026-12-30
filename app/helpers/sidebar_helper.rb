module SidebarHelper
  # Everything that's reached from the Accounts page, where the sidebar lists the accounts too.
  UNDER_ACCOUNTS = %w[accounts bank_accounts bank_connections file_imports].freeze

  def under_accounts? = UNDER_ACCOUNTS.include?(controller_name)

  # The same ones as on the Accounts page, in the same order.
  def sidebar_accounts = @sidebar_accounts ||= Current.user.accounts.money.active.order(:name).to_a

  # The one whose page this is, even while it's being changed.
  def sidebar_account = (sidebar_accounts.find { |account| account.id.to_s == params[:id] } if controller_name == "accounts")

  # A heading that the sidebar links to, under the page's name. Headings that aren't on the page today aren't listed.
  # `label` is for a shorter name there.
  def sidebar_heading(title, id:, label: title)
    sidebar_headings[id] = label
    h2({id:}, title)
  end

  def sidebar_headings = @sidebar_headings ||= {}

  # The page itself, or one that's reached from it, such as a category.
  def here_in_sidebar?(path)
    case path
    when accounts_path then under_accounts? && !sidebar_account
    when plans_path then controller_name == "plans"
    when categories_path then controller_name == "categories"
    when rules_path then controller_name == "rules"
    when movements_path then controller_name == "movements"
    when transfers_path then %w[transfers unseen_accounts].include?(controller_name)
    else current_page?(path)
    end
  end
end
