module MoneyHelper
  MOVEMENT_WORDS = {
    "spending" => {title: "Money out", account: "From which account?"},
    "income" => {title: "Money in", account: "Into which account?"},
    "transfer" => {title: "Move money", account: "From"}
  }.freeze

  # An amount that stays on one line and lines up with others.
  def money_tag(money, change: false)
    text = (change && money.positive?) ? "+#{money}" : money.to_s
    tag.span(text, class: ["money", ("money--in" if change && money.positive?)])
  end

  # What a movement did: to one account if it's given, or altogether.
  def movement_amount(movement, account: nil)
    return money_tag(movement.entry_for(account).money, change: true) if account
    return money_tag(movement.money_entries.first.money, change: true) unless movement.kind == "transfer"

    amounts = [movement.leaving.money.abs, movement.arriving.money].uniq
    safe_join(amounts.map { |money| money_tag(money) }, " → ")
  end

  def movement_place(movement)
    return movement.money_entries.first.account.name unless movement.kind == "transfer"

    "#{movement.leaving.account.name} to #{movement.arriving.account.name}"
  end

  # The line under a movement's description. It leaves out what the page is already about.
  def movement_details(movement, month)
    place = movement_place(movement) unless month.account && movement.kind != "transfer"
    category = movement.category unless month.category
    [movement.date.strftime("%-d %B"), place, (category.name if category && !category.uncategorised?)].compact.join(" · ")
  end

  def category_name(category) = category.uncategorised? ? "Uncategorised" : category.name

  def account_choices(accounts) = accounts.map { |account| ["#{account.name} (#{account.currency})", account.id] }
end
