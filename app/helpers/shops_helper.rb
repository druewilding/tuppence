module ShopsHelper
  # What to ask an AI app, which can tell what kind of shop each one is.
  ASKS = ["What do I subscribe to?", "Where do I eat out most?", "Where did I spend more than last month?"].freeze

  # Under a shop's name in the list. It says how far back that goes, as its own page has every payment.
  def shop_details(shop, period)
    label, months = ShopsController::PERIODS.fetch(period)
    [[shop_count(shop).upcase_first, ("in #{label}" if months)].compact.join(" "), *shop.bank_names.first(1)].join(" · ")
  end

  # What finds it in the list: its name, and what the bank says if the owner named it, in the order that a payment has them too.
  def shop_words(shop) = [*shop.bank_names, shop.name].join(" ")

  # What the bank calls the payments that the owner named.
  def shop_bank_names(shop) = shop.bank_names.map { |name| "“#{name}”" }.to_sentence(two_words_connector: " or ", last_word_connector: " or ")

  # The line at the top of its page.
  def shop_summary(shop)
    return "Only refunds, since #{shop.first_on.to_fs(:day)}." if shop.count.zero?
    return "You've paid once, on #{shop.last_on.to_fs(:day)}." if shop.count == 1 && shop.first_on == shop.last_on

    "You've paid #{shop_count(shop)} since #{shop.first_on.to_fs(:day)}, and it's usually about #{shop.usual.to_sentence(two_words_connector: " or ", last_word_connector: " or ")}."
  end

  # Each list of shops, with its heading if there are several. Amounts in different currencies can't be compared, so the
  # biggest are listed for each one: the main currency, and then the one with the most shops. Its amounts are what to show beside each shop.
  def shop_lists(shops, order)
    return {nil => shops.map { |shop| [shop, shop.spent] }} if order == "often"

    lists = shops.flat_map { |shop| shop.spent.map { |money| [shop, [money]] } }.group_by { |_, (money)| money.currency }
    lists.sort_by { |currency, some| [(currency == Current.user.main_currency) ? 0 : 1, -some.size, currency] }.to_h do |currency, some|
      [(in_currency(currency) if lists.many?), some.sort_by.with_index { |(_, (money)), index| [-money.minor_units, index] }]
    end
  end

  private

  def shop_count(shop)
    case shop.count
    when 0 then "only refunds"
    when 1 then "once"
    else "#{shop.count} times"
    end
  end
end
