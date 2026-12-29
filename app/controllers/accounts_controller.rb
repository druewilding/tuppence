# The owner's accounts. Only ever finds money accounts, never the ledger's own.
class AccountsController < ApplicationController
  before_action :find_account, only: [:show, :edit, :update, :destroy]

  def index
    @accounts = Current.user.accounts.money.order(:name).to_a
    @balances = Account.balances(@accounts)
    @totals = Current.user.balances
  end

  def show
    @month = MoneyMonth.new(Current.user, account: @account, start: MoneyMonth.parse_start(params[:month]))
  end

  def new
    @account = Current.user.accounts.new(kind: "current", opened_on: Date.current.beginning_of_month)
  end

  def create
    @account = Current.user.accounts.new(account_params(:currency))
    if @account.save
      redirect_to accounts_path, notice: "Added #{@account.name}."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @account.update(account_params)
      redirect_to account_path(@account), notice: "Saved #{@account.name}."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @account.remove
      redirect_to accounts_path, status: :see_other, notice: "Deleted #{@account.name}."
    else
      redirect_to account_path(@account), status: :see_other, alert: "Money has moved through #{@account.name}, so I can't delete it."
    end
  end

  private

  def find_account
    @account = Current.user.accounts.money.find(params[:id])
  end

  # An account's currency never changes, so it's only allowed when adding one.
  def account_params(*extra)
    allowed = params.expect(account: [:name, :kind, :opened_on, :starting_balance, *extra])
    # The other kinds are the ledger's.
    allowed[:kind] = nil unless Account::MONEY_KINDS.key?(allowed[:kind])
    allowed
  end
end
