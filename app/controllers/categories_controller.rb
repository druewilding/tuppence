# What the owner sorts their spending and income into. The same ones are used for every account.
class CategoriesController < ApplicationController
  before_action :find_category, only: [:edit, :update, :destroy]

  # One month in one currency. The currencies are the same for every month, so that going from one month to another keeps the choice.
  def index
    @categories = Current.user.accounts.categories.order(:name).group_by(&:kind)
    @month = MoneyMonth.new(Current.user, start: MoneyMonth.parse_start(params[:month]))
    @currencies = Trends.currencies(Current.user)
    @currency = params[:currency].presence_in(@currencies) || @currencies.first
    @spending, income = Account::CATEGORY_KINDS.map { |kind| @month.by_category(kind).select { |_, money| money.currency == @currency } }
    # What each category came to.
    @amounts = [*@spending, *income].to_h
  end

  # Money without a category has a page too, so that the owner can sort through it.
  def show
    @category = Current.user.accounts.any_category.find(params[:id])
    @month = MoneyMonth.new(Current.user, category: @category, start: MoneyMonth.parse_start(params[:month]))
    @histories = CategoryHistory.all(@category, showing: @month.start).select(&:any?)
  end

  def new
    @category = Current.user.accounts.new(kind: allowed_kind(params[:kind]) || "spending")
  end

  def create
    details = params.expect(category: [:name, :kind, :emoji])
    @category = Current.user.accounts.new(name: details[:name], emoji: details[:emoji], kind: allowed_kind(details[:kind]))
    if @category.save
      redirect_to categories_path, notice: "Added #{@category.name}."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @category.change(params.expect(category: [:name, :emoji]))
      redirect_to category_path(@category), notice: "Saved #{@category.name}."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @category.remove_category
    redirect_to categories_path, status: :see_other, notice: "Removed #{@category.name}."
  end

  private

  def find_category
    @category = Current.user.accounts.categories.find(params[:id])
  end

  # The other kinds are the owner's accounts, or the ledger's.
  def allowed_kind(kind) = kind.presence_in(Account::CATEGORY_KINDS)
end
