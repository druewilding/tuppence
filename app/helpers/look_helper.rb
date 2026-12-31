# The little pictures: icons in the menus, and emoji in soft circles beside names.
module LookHelper
  ICONS = {
    home: "M4 11l8-7 8 7v8a1 1 0 0 1-1 1h-4v-6H9v6H5a1 1 0 0 1-1-1z",
    plan: "M7 5h10a3 3 0 0 1 3 3v9a3 3 0 0 1-3 3H7a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3zM8 3v4M16 3v4M8 13l3 3 5-6",
    buckets: "M4 8h16l-2 11a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1zM6 8a6 5 0 0 1 12 0",
    money: "M7 20V5M3 9l4-4 4 4M17 4v15M13 15l4 4 4-4",
    to_sort: "M4 7h16M4 12h11M4 17h6",
    expected: "M12 4a8 8 0 1 1 0 16 8 8 0 0 1 0-16zM12 8v4l3 2",
    accounts: "M6 6h12a3 3 0 0 1 3 3v7a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V9a3 3 0 0 1 3-3zM3 10.5h18M15 15h2",
    categories: "M12 4H5a1 1 0 0 0-1 1v7l8 8 8-8zM8.5 8.5v.01",
    shops: "M5 9h14l-1 11H6zM9 12V7a3 3 0 0 1 6 0v5",
    trends: "M4 17l5-6 4 3 7-8M15 6h5v5",
    rules: "M4 6l1.5 1.5L8 5M12 6.5h8M4 12l1.5 1.5L8 11M12 12.5h8M4 18l1.5 1.5L8 17M12 18.5h8",
    transfers: "M4 8h15M15 4l4 4-4 4M20 16H5M9 12l-4 4 4 4",
    ai_apps: "M6 5h12a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3h-6l-5 4v-4H6a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3zM8.5 11v.01M12 11v.01M15.5 11v.01",
    backups: "M7 18a4 4 0 0 1-.5-7.97A6 6 0 0 1 18 9a4.5 4.5 0 0 1 0 9M12 20v-8M9 14.5l3-3 3 3",
    security: "M12 3l7 3v5c0 5-3 8.5-7 10-4-1.5-7-5-7-10V6zM9 12l2 2 4-4",
    settings: "M12 9.5a2.5 2.5 0 1 1 0 5 2.5 2.5 0 0 1 0-5zM10.5 5.6L10.7 3.1L13.3 3.1L13.5 5.6L15.4 6.4L17.4 4.8L19.2 6.6L17.6 8.6L18.4 10.5L20.9 10.7L20.9 13.3L18.4 13.5L17.6 15.4L19.2 17.4L17.4 19.2L15.4 17.6L13.5 18.4L13.3 20.9L10.7 20.9L10.5 18.4L8.6 17.6L6.6 19.2L4.8 17.4L6.4 15.4L5.6 13.5L3.1 13.3L3.1 10.7L5.6 10.5L6.4 8.6L4.8 6.6L6.6 4.8L8.6 6.4z",
    more: "M5 12v.01M12 12v.01M19 12v.01"
  }.freeze
  TINTS = 4

  # Only for show, as there are always words beside it.
  def icon(name) = tag.svg(tag.path(d: ICONS.fetch(name)), class: ["icon", "icon--#{name}"], viewBox: "0 0 24 24", "aria-hidden": true)

  # An emoji in a soft circle. The same `tint` always gives the same colour. klods needs telling that it's already HTML.
  def bubble(emoji, tint: 0) = Klods::Core.raw(tag.span(emoji, class: ["bubble", "bubble--#{tint.to_i % TINTS}"], "aria-hidden": true))

  def account_bubble(account) = bubble(account.money_emoji, tint: account.id)

  def category_bubble(category) = bubble(category.category_emoji, tint: category.id)

  # For a browser, from what Session calls it.
  def device_emoji(device) = device.match?(/Android|iPhone|iPad/) ? "📱" : "💻"

  # For an amount in a plan. One that's put aside doesn't have a category, nor does one whose category has been removed.
  def pot_bubble(line)
    return category_bubble(line.category) if line.category

    (line.kind == "category") ? bubble("🗓️", tint: 1) : bubble("☂️", tint: 3)
  end

  def movement_bubble(movement)
    case movement.kind
    when "transfer" then bubble(Account::UNSEEN_EMOJI)
    when "opening" then bubble("🌱")
    else category_bubble(movement.category)
    end
  end

  def star_tag = safe_join([" ", tag.span("⭐", class: "star", role: "img", "aria-label": "favourite")])

  # The heading for a day's payments.
  def day_words(date)
    name = {Date.current => "Today", Date.yesterday => "Yesterday"}[date]
    [name, date.to_fs(:day)].compact.join(", ")
  end
end
