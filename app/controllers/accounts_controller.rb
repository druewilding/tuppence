# The owner's accounts. Only ever finds money accounts, never the ledger's own.
class AccountsController < ApplicationController
  include BankVisits

  before_action :find_account, except: [:index, :new, :create]
  before_action :needs_to_be_open, only: [:edit, :update, :star, :unstar]

  def index
    @accounts = Current.user.accounts.money.active.starred_first.to_a
    @closed = Current.user.accounts.money.closed.order(:name).to_a
    @balances = Account.balances(@accounts)
    @histories = BalanceHistory.all(@accounts)
    @totals = Current.user.balances
    @round = BankRound.new(Current.user)
    @banks = Current.user.bank_connections.approved.order(:bank_name, :id)
  end

  def show
    @history = BalanceHistory.all([@account]).fetch(@account.id) unless @account.closed?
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
    if @account.change(account_params)
      # Its bank may have payments from the days it covers now.
      @account.bank_account&.fetch_later(browser: browser_for_bank) if @account.saved_change_to_opened_on?
      redirect_to account_path(@account), notice: "Saved #{@account.name}."
    elsif @account.closed?
      needs_to_be_open
    else
      render :edit, status: :unprocessable_content
    end
  end

  def close
    if @account.close
      redirect_to account_path(@account), notice: "Closed #{@account.name}."
    else
      redirect_to edit_account_path(@account), alert: "There's still money in #{@account.name}, so I can't close it."
    end
  end

  def reopen
    @account.reopen
    redirect_to account_path(@account), notice: "Reopened #{@account.name}."
  end

  # Favourites come first, and they're on the home page.
  def star
    @account.update!(starred: true)
    redirect_to account_path(@account), status: :see_other, notice: "#{@account.name} is a favourite now. You'll find it on the home page."
  end

  def unstar
    @account.update!(starred: false)
    redirect_to account_path(@account), status: :see_other, notice: "#{@account.name} isn't a favourite any more."
  end

  # Says what will be lost, and asks for the account's name.
  def delete
    count_what_goes
  end

  def destroy
    wrong_name = params.key?(:typed_name) && !named?
    if !wrong_name && @account.remove(even_if_used: named?)
      redirect_to accounts_path, status: :see_other, notice: "Deleted #{@account.name}."
    else
      flash.now[:alert] = "That isn't the account's name, so I haven't deleted anything." if wrong_name
      count_what_goes
      render :delete, status: :unprocessable_content
    end
  end

  private

  def find_account
    @account = Current.user.accounts.money.find(params[:id])
  end

  def needs_to_be_open
    redirect_to account_path(@account), status: :see_other, alert: "#{@account.name} is closed. Reopen it first." if @account.closed?
  end

  def named? = params[:typed_name].to_s.squish.casecmp?(@account.name)

  def count_what_goes
    @transfers = @account.movements.where(kind: "transfer").count
    @others = @account.movements.where(kind: %w[spending income]).count
  end

  # An account's currency never changes, so it's only allowed when adding one.
  def account_params(*extra)
    allowed = params.expect(account: [:name, :kind, :emoji, :opened_on, :starting_balance, *extra])
    # The other kinds are the ledger's.
    allowed[:kind] = nil unless Account::MONEY_KINDS.key?(allowed[:kind])
    allowed
  end
end
