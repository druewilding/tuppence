module SidebarHelper
  # What the owner comes here for. On a phone, the first few are along the bottom of the screen too.
  MAIN_PAGES = {
    "Home" => [:root_path, :home], "Plan" => [:plans_path, :plan], "Accounts" => [:accounts_path, :accounts],
    "Money in and out" => [:movements_path, :money], "Categories" => [:categories_path, :categories], "To sort" => [:to_sort_index_path, :to_sort]
  }.freeze
  # What keeps it all going.
  OTHER_PAGES = {
    "Rules" => :rules_path, "Transfers" => :transfers_path, "Connect an AI app" => :connect_path, "Connected apps" => :connected_apps_path,
    "Backups" => :backups_path, "Security" => :security_path
  }.freeze
  ALONG_THE_BOTTOM = {"Money in and out" => "Money"}.freeze

  def bottom_pages = MAIN_PAGES.first(4).map { |name, (path, icon)| [ALONG_THE_BOTTOM.fetch(name, name), public_send(path), icon] }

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
    when plans_path then controller_name == "plans"
    when categories_path then controller_name == "categories"
    when rules_path then controller_name == "rules"
    when movements_path then controller_name == "movements" && !sidebar_account
    when transfers_path then %w[transfers unseen_accounts].include?(controller_name)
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
