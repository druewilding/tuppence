module RulesHelper
  # How many rules the page can show without folding them away.
  FEW = 8

  # Things to say to an AI app about them.
  ASKS = [
    "Look at my payments in Tuppence that aren't sorted yet. Suggest some rules for them, and show me what they'd do",
    "Which shops do I pay most often that don't have a category?",
    "Always put Example Shop in Groceries"
  ].freeze

  # The currencies a rule's amounts can be in, starting with the one it has.
  def rule_currencies(rule) = [rule&.currency_in_database, *Current.user.accounts.money.distinct.order(:currency).pluck(:currency)].compact.uniq

  # Which amounts a rule is for, or nothing if it's for all of them.
  def rule_amounts(rule)
    if rule.at_least && rule.at_most
      "#{rule.at_least} to #{rule.at_most}"
    elsif rule.at_least
      "#{rule.at_least} or more"
    elsif rule.at_most
      "#{rule.at_most} or less"
    end
  end

  # Whether to show the amounts in its form: if it has any, or there's something wrong with what was typed.
  def rule_about_amounts?(rule) = [rule.at_least_text, rule.at_most_text].any?(&:present?) || %i[at_least_text at_most_text currency].any? { |field| rule.errors.include?(field) }

  def shop_type_choices = [["Choose a type", ""], *ShopType::ALL.sort_by(&:name).map { |type| [type.name, type.key] }]

  # A type of shop can only be for money out.
  def rule_category_choices(rule)
    categories = Current.user.accounts.categories.order(:name).group_by(&:kind)
    groups = {"spending" => "Money out", "income" => "Money in"}.first(rule.for_shop_type? ? 1 : 2).map do |kind, title|
      [title, categories.fetch(kind, []).map { |category| [category_choice(category), category.id] }]
    end
    unseen = Current.user.accounts.unseen.order(:name).map { |account| [category_choice(account), account.id] }
    groups << [MoneyHelper::UNSEEN, unseen] if unseen.any? && !rule.for_shop_type?
    grouped_options_for_select(groups, rule.category_id, prompt: "Choose a category")
  end

  # What to start a rule for this name with: its longest part without a hidden number.
  def rule_words(name) = name.split(HiddenNumbers::HIDDEN).map { |part| part.gsub(/\A[^[:alnum:]?]+|[^[:alnum:]?]+\z/, "") }.max_by(&:length).to_s.first(100)
end
