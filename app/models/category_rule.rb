# The owner's own rule for sorting payments, such as "anything from Example Supermarket is Groceries". It can be only for
# some amounts, to tell apart things that are paid for in the same place. CategorySorter puts the rules to use.
#
# A category is for money out or money in, so its rules are too. One for money out can be for money in as well
# (`money_in_too`), which then counts as a refund. Its category can also be an account that Tuppence can't see, and then the
# rule is always for both.
#
# Instead of words, it can be for a ShopType, such as "any restaurant or bar is Eating out". Its words are then empty.
class CategoryRule < ApplicationRecord
  belongs_to :user
  belongs_to :category, class_name: "Account", optional: true
  # When an AI app added it or last changed it, unless the owner has changed it since.
  belongs_to :rule_change, optional: true
  # The payments it has sorted.
  has_many :movements, dependent: :nullify

  normalizes :words, with: ->(words) { words.unicode_normalize.squish }

  before_validation { self.words ||= "" }

  validates :words, presence: true, unless: :for_shop_type?
  validates :words, length: {maximum: 100}
  validates :words, absence: {message: "can't be in a rule for a type of shop"}, if: :for_shop_type?
  validates :shop_type, inclusion: {in: ShopType::KEYS, message: "needs choosing"}, allow_nil: true
  validates :words, format: {with: /\A.*[[:alnum:]].*[[:alnum:]].*\z/, message: "needs at least two letters or numbers"}, allow_blank: true
  validate :category_is_the_owners, :amounts_make_sense, :is_the_only_one
  before_update { self.rule_change = nil if changed? && !rule_change_id_changed? }
  after_save { @typed = nil }

  # The rule that's already there for the same thing, if that's why this one isn't valid.
  attr_reader :twin

  # Saves the rule and sorts everything again. Returns false, and changes nothing, if it isn't valid.
  def change(details)
    transaction do
      next false unless update(details)

      CategorySorter.new(user).call
      true
    end
  end

  # Takes the rule away. What it had sorted goes to the next rule that fits, or back to being uncategorised.
  def remove
    transaction do
      CategorySorter.new(user, without: self).call
      destroy!
    end
  end

  def fits?(payment) = fits_name?(payment.words, payment.shop_type) && fits_money?(payment)

  # The slow half, which is the same for every payment with this name at this type of shop.
  def fits_name?(name, type) = for_shop_type? ? type == shop_type : name.match?(pattern)

  def fits_money?(payment) = (made_for?(payment.kind) || (both_ways? && payment.kind == "income")) && amount_fits?(payment.money.abs)

  # Whether it's a rule for money out that sorts what comes back too. It makes no difference to any other rule.
  def both_ways? = money_in_too? && category&.kind == "spending"

  # Its words, from the start of a word, and up to the end of one if they have to be whole. A branch number can come straight after.
  def pattern
    @patterns ||= {}
    @patterns[[words, whole_words]] ||= /(?<![[:alnum:]])#{Spelling.pattern(words)}#{word_end if whole_words?}/i
  end

  # The only way it sorts money, if it doesn't sort both.
  def only_kind = (category.kind unless category.unseen? || both_ways?)

  # True as soon as it's meant to be, even if the owner hasn't chosen which type yet.
  def for_shop_type? = !shop_type.nil?

  # What to call it in a sentence, such as “example supermarket” or restaurants, cafés and bars.
  def title = ShopType.find(shop_type)&.name&.downcase_first || "“#{words}”"

  # When several rules fit a payment, the one that says the most wins: the longest words, then one
  # whose category is for this kind of payment, as it isn't there for what comes back, and then one with amounts.
  # One for a type of shop has no words, so any other rule beats it.
  def strength(kind) = [letters.sum(&:length), made_for?(kind) ? 1 : 0, currency ? 1 : 0, id || Float::INFINITY]

  def at_least = money_for(at_least_minor_units)

  def at_most = money_for(at_most_minor_units)

  # The amounts as text, for a form.
  %w[at_least at_most].each do |name|
    define_method(:"#{name}_text") { typed.fetch(name) { public_send(name)&.to_plain_s } }
    define_method(:"#{name}_text=") { |text| typed[name] = text.to_s }
  end

  private

  def made_for?(kind) = category.unseen? || category.kind == kind

  # A garbled letter is part of the word too.
  def word_end = "(?!#{words.match?(/\d[^[:alnum:]]*\z/) ? "[[:alnum:]]" : "[[:alpha:]]"}|#{Spelling::MID_WORD})"

  def typed = @typed ||= {}

  def money_for(minor_units) = (Money.new(minor_units:, currency:) if minor_units)

  def amount_fits?(money)
    return true unless currency

    money.currency == currency && (at_least_minor_units || 0) <= money.minor_units && money.minor_units <= (at_most_minor_units || Float::INFINITY)
  end

  def letters = Spelling.words(words)

  def category_is_the_owners
    if !category || category.user_id != user_id || !category.sorted_into? || category.uncategorised?
      errors.add(:category_id, category_id ? "isn't here any more, so choose another one" : "needs choosing")
    elsif for_shop_type? && category.kind != "spending"
      # Money from a shop is a refund, and shops aren't accounts.
      errors.add(:category_id, "needs to be one for money out, as this is for a type of shop")
    end
  end

  def amounts_make_sense
    if typed.any?
      amounts = %w[at_least at_most].index_with { |name| public_send(:"#{name}_text").presence }
      return assign_attributes(currency: nil, at_least_minor_units: nil, at_most_minor_units: nil) if amounts.values.none?
      return errors.add(:currency, "needs choosing") unless Money::DECIMAL_PLACES.key?(currency)

      amounts.each { |name, text| read_amount(name, text) }
    elsif at_least_minor_units || at_most_minor_units
      errors.add(:currency, "needs choosing") unless Money::DECIMAL_PLACES.key?(currency)
    else
      self.currency = nil
    end
    errors.add(:at_most_text, "needs to be at least as much as the other one") if errors.empty? && at_least && at_most && at_most.minor_units < at_least.minor_units
  end

  def read_amount(name, text)
    money = Money.parse(text, currency) if text
    errors.add(:"#{name}_text", "doesn't look like an amount. Try something like 1234.50") if text && !money&.positive?
    self[:"#{name}_minor_units"] = money&.minor_units
  end

  def is_the_only_one
    @twin = nil
    return if errors.any?

    same = user.category_rules.where.not(id:).where(shop_type:, currency:, at_least_minor_units:, at_most_minor_units:).includes(:category)
    @twin = same.find { |rule| rule.words.downcase == words.downcase && (rule.category.kind == category.kind || rule.category.unseen? || category.unseen?) }
    errors.add(for_shop_type? ? :shop_type : :words, "already has a rule") if @twin
  end
end
