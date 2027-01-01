# The owner's rules for sorting payments into categories.
class RulesController < ApplicationController
  # How many shops to offer a rule for.
  NEXT = 15

  # How many of the latest things that AI apps have done to show, along with any older ones that can be undone.
  CHANGES = 10

  # Money out first, then money in, then accounts that Tuppence can't see.
  GROUPS = %w[spending income unseen].freeze

  before_action :find_rule, only: [:edit, :update, :destroy]

  def index
    @rules = Current.user.category_rules.includes(:category, :rule_change).sort_by { |rule| [GROUPS.index(rule.category.kind), rule.category.name.downcase, rule.title.downcase] }
    @counts = Current.user.movements.where(category_rule: @rules).group(:category_rule_id).count
    unsorted = PayeeSummary.unsorted(Current.user)
    @unsorted = unsorted.first(NEXT)
    @unsorted_types = ShopType.tally(unsorted)
    @changes = Current.user.rule_changes.worth_showing(CHANGES).includes(:category_rules)
    @categories = Current.user.accounts.categories.or(Current.user.accounts.unseen).index_by(&:id)
  end

  # With a shop_type, even an empty one, it's a rule for a type of shop.
  def new
    @rule = new_rule(category_id: params[:category], shop_type: params[:shop_type])
  end

  # Also shows what a rule would do before it's added. That isn't a GET, as addresses end up in logs and the browser's
  # history. Those buttons are outside Turbo, which would expect to be sent somewhere else.
  def create
    @rule = new_rule(rule_params)
    return render(:new) if params.key?(:start)
    return preview(:new) if params.key?(:preview)

    if @rule.change({})
      redirect_to page_for(@rule), notice: "Added your rule. #{what_it_sorted}"
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if params.key?(:preview)
      @rule.assign_attributes(rule_params)
      return preview(:edit)
    end

    if @rule.change(rule_params)
      redirect_to page_for(@rule), notice: "Saved your rule. #{what_it_sorted}"
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @rule.remove
    redirect_to page_for(@rule), status: :see_other, notice: "Removed your rule for #{@rule.title}."
  end

  private

  # It sorts what comes back too, unless the owner unticks that.
  def new_rule(details) = Current.user.category_rules.new(money_in_too: true).tap { |rule| rule.assign_attributes(details) }

  def find_rule
    @rule = Current.user.category_rules.find(params[:id])
    # As it's saved, whatever the form says.
    @title = @rule.title
  end

  def preview(page)
    return render(page, status: :unprocessable_content) unless @rule.valid?

    @matches = CategorySorter.new(Current.user).preview(@rule)
    render page
  end

  # Back to the account that Tuppence can't see, if it's for one.
  def page_for(rule) = rule.category.unseen? ? unseen_account_path(rule.category) : rules_path

  def what_it_sorted
    count = @rule.movements.count
    count.zero? ? "Nothing fits it yet." : "It's sorted #{helpers.pluralize(count, "payment")}."
  end

  # Without a choice of currencies, it's the only one there is.
  def rule_params
    details = params.expect(rule: [:words, :whole_words, :money_in_too, :shop_type, :category_id, :at_least_text, :at_most_text, :currency])
    details[:currency] ||= helpers.rule_currencies(@rule).first if details.key?(:at_least_text) || details.key?(:at_most_text)
    details
  end
end
