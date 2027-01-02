module MoneyHelper
  MOVEMENT_WORDS = {
    "spending" => {title: "Money out", account: "From which account?"},
    "income" => {title: "Money in", account: "Into which account?"},
    "transfer" => {title: "Move money", account: "From"}
  }.freeze

  UNSEEN = "Accounts I can't see"
  # How many the Money page shows for each currency.
  BIGGEST_CATEGORIES = 3

  # An amount that stays on one line and lines up with others.
  def money_tag(money, change: false)
    text = (change && money.positive?) ? "+#{money}" : money.to_s
    numeric({variant: ("success" if change && money.positive?)}, text)
  end

  # A month on a button beside another one, which only needs its year if that's different. It has to stay on one line on a phone.
  def short_month(start, beside:) = start&.strftime((start.year == beside.year) ? "%b" : "%b\u00a0%Y")

  # The heading for what's in one currency, wherever there are several.
  def in_currency(currency) = "In #{Money::NAMES.fetch(currency)}"

  # What a script needs to write amounts the way Money#to_s does.
  def currency_data(currency)
    before, after = Money.symbols(currency)
    {places: Money::DECIMAL_PLACES.fetch(currency), before:, after:}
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

  # The line under a movement's description. It leaves out what the page is already about: one account or category.
  def movement_details(movement, account: nil, category: nil)
    place = movement_place(movement) unless account && movement.kind != "transfer"
    what = (movement.category.uncategorised? ? "Not sorted yet" : movement.category.name) if movement.category && !category
    [("Refund" if movement.refund?), what, place].compact.join(" · ")
  end

  # The start of what the owner wrote about it, for a list. All of it is on the payment's own page.
  def movement_note(movement) = (tag.p(movement.note.squish.truncate(120), class: "money-row__note") if movement.note)

  def note_help = ["Anything you'd like to remember.", ("AI apps can't see it." if Current.user.ai_features?)].compact.join(" ")

  # Things to say to an AI app about naming payments.
  NAME_ASKS = ["Which payments have a vague name?", "The PayPal payment in March was for Dropbox", "Is there anything from PayPal that could be a yearly bill?"].freeze

  # How many payments an app named, or took the names from.
  def named_words(change)
    count = pluralize(change.items.size, "payment")
    (change.items.none? { |item| item["after"] }) ? "#{change.app_name} took the names from #{count}" : "#{change.app_name} named #{count}"
  end

  # How long the other end of a possible transfer took. Some banks write it down before it has left.
  def transfer_wait(pair)
    return "Arrived the same day" if pair.days.zero?

    "Arrived #{pluralize(pair.days.abs, "day")} #{pair.days.positive? ? "later" : "earlier"}"
  end

  # What a search came to, which screen readers say.
  def search_words(search)
    return "" unless search&.any?
    return "I can't find anything like that." if search.nothing?
    return "The latest #{MoneySearch::MOST} of #{search.count} payments. Another word would find fewer." if search.count > MoneySearch::MOST

    search.count.zero? ? "No payments, but here's what else I found." : pluralize(search.count, "payment")
  end

  def category_name(category) = category.uncategorised? ? "Uncategorised" : category.name

  # With its emoji, which screen readers skip, as the name says it all.
  def category_label(category) = safe_join([tag.span(category.category_emoji, "aria-hidden": true), " ", category_name(category)])

  # For the choices in a menu, which can only be text.
  def category_choice(category) = "#{category.category_emoji} #{category.name}"

  # Money in is either income or a refund, so its categories come in groups. So do accounts that Tuppence can't see.
  # `none` is what to call the choice of no category.
  def category_choices(form, none: "Uncategorised")
    choices = form.categories.map { |category| [category_choice(category), category.id] }
    refunds = form.refund_categories.map { |category| [category.uncategorised? ? "Uncategorised refund" : category_choice(category), category.id] }
    unseen = form.unseen_accounts.map { |account| [category_choice(account), account.id] }
    return [[none, ""], *choices] if refunds.empty? && unseen.empty?

    # These are made here, as To sort's menu isn't klods' own. `none` stays out of the groups, or a browser would take it for
    # an answer in a menu that needs one.
    groups = [[MOVEMENT_WORDS.dig(form.kind, :title), choices], ["Refunds", refunds], [UNSEEN, unseen]].reject { |_, some| some.empty? }
    grouped_options_for_select(groups, form.category_id, prompt: none)
  end

  def account_choices(accounts) = accounts.map { |account| ["#{account.name} (#{account.currency})", account.id] }
end
