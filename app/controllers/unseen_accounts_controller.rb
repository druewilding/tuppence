# Accounts that Tuppence can't see, such as one at a bank that can't be connected, or someone else's. Money to and from
# them doesn't count as spending or income.
class UnseenAccountsController < ApplicationController
  # How many names to offer a rule for.
  NEXT = 15

  before_action :find_account, only: [:show, :edit, :update, :destroy]

  def show
    @month = MoneyMonth.new(Current.user, category: @account, start: MoneyMonth.parse_start(params[:month]))
    @flows = @account.flows
    @rules = Current.user.category_rules.where(category: @account).sort_by { |rule| rule.words.downcase }
    @counts = Current.user.movements.where(category_rule: @rules).group(:category_rule_id).count
    # Shops aren't accounts.
    @unsorted = PayeeSummary.unsorted(Current.user, one_sided: true).reject(&:shop_kind).first(NEXT)
  end

  def new
    @account = Current.user.accounts.new(kind: "unseen")
  end

  def create
    @account = Current.user.accounts.new(kind: "unseen", **account_params)
    if @account.save
      redirect_to unseen_account_path(@account), notice: "Added #{@account.name}. Now tell me which payments are to or from it."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @account.change(account_params)
      redirect_to unseen_account_path(@account), notice: "Saved #{@account.name}."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @account.remove_category
    redirect_to transfers_path, status: :see_other, notice: "Removed #{@account.name}."
  end

  private

  def find_account
    @account = Current.user.accounts.unseen.find(params[:id])
  end

  def account_params = params.expect(unseen_account: [:name, :emoji])
end
