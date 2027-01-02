module SidebarHelper
  # What the owner comes here for.
  MAIN_PAGES = {
    "Home" => [:root_path, :home], "Plan" => [:plans_path, :plan], "Accounts" => [:accounts_path, :accounts],
    "Money" => [:movements_path, :money], "Expected" => [:expected_payments_path, :expected], "To sort" => [:to_sort_index_path, :to_sort],
    "Trends" => [:trends_path, :trends]
  }.freeze
  # What the money is for.
  MONEY_FOR_PAGES = {
    "Shops" => [:shops_path, :shops], "Categories" => [:categories_path, :categories], "Buckets" => [:buckets_path, :buckets],
    "Bills ahead" => [:bills_ahead_path, :bills_ahead]
  }.freeze
  # The ones along the bottom of the screen on a phone. Money isn't, as the home page has the latest payments and leads there.
  BOTTOM_PAGES = MAIN_PAGES.slice("Home", "Plan", "Accounts", "Trends").freeze
  # What keeps it all going.
  OTHER_PAGES = {
    "Rules" => [:rules_path, :rules], "Transfers" => [:transfers_path, :transfers], "AI apps" => [:connect_path, :ai_apps],
    "Backups" => [:backups_path, :backups], "Security" => [:security_path, :security]
  }.freeze

  # What's new in each version, and whether there's a newer one.
  RELEASES = "https://github.com/druewilding/tuppence/releases"

  # The owner can turn AI features off.
  def other_pages = Current.user.ai_features? ? OTHER_PAGES : OTHER_PAGES.except("AI apps")

  def bottom_pages = BOTTOM_PAGES.map { |name, (path, icon)| [name, public_send(path), icon] }

  # Whether this page is one of the others, which a phone only shows in the sidebar.
  def here_in_more? = current_page?(settings_path) || [*MAIN_PAGES.except(*BOTTOM_PAGES.keys), *MONEY_FOR_PAGES, *other_pages].any? { |_, (path, _)| here_in_sidebar?(public_send(path)) }

  # Everything that's reached from the Accounts page, where the sidebar lists the accounts too. It also does for a payment
  # that's in one of them.
  UNDER_ACCOUNTS = %w[accounts bank_accounts bank_connections file_imports].freeze

  def under_accounts? = UNDER_ACCOUNTS.include?(controller_name) || sidebar_account.present?

  # The same ones as on the Accounts page, in the same order.
  def sidebar_accounts = @sidebar_accounts ||= Current.user.accounts.money.active.starred_first.to_a

  # The one whose page this is, even while it's being changed, or the one that this payment is in.
  def sidebar_account
    return @sidebar_account if defined?(@sidebar_account)

    id = case controller_name
    when "accounts" then params[:id].to_i
    when "movements" then movement_account_id
    end
    @sidebar_account = (sidebar_accounts.find { |account| account.id == id } if id)
  end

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
    when expected_payments_path then controller_name == "expected_payments"
    when plans_path then controller_name == "plans"
    when buckets_path then %w[buckets bucket_moves].include?(controller_name)
    when categories_path then controller_name == "categories"
    when shops_path then controller_name == "shops"
    when rules_path then controller_name == "rules"
    when movements_path then controller_name == "movements" && !sidebar_account
    when transfers_path then %w[transfers unseen_accounts].include?(controller_name)
    when connect_path then controller_name == "connect"
    when security_path then %w[security passkeys recovery_codes].include?(controller_name)
    else current_page?(path)
    end
  end

  private

  # A transfer is in two accounts, so it's the one the owner came from, or else the one the money left. It's as saved,
  # whatever the form says. A new payment only has one if it was started from an account's page.
  def movement_account_id
    came_from = params[:account].to_i if params[:account].present?
    return came_from unless @movement

    ids = Entry.where(movement_id: @movement.id).order(:minor_units).pluck(:account_id) & sidebar_accounts.map(&:id)
    ids.include?(came_from) ? came_from : ids.first
  end
end
