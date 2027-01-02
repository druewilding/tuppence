# Choosing where an account at the bank belongs here, and fetching its payments.
class BankAccountsController < ApplicationController
  include BankVisits

  before_action :find_bank_account, except: :fetch_all
  before_action :needs_choosing, only: [:edit, :update]

  def edit
    @account = Account.new(name: @bank_account.label, kind: @bank_account.kind)
  end

  def update
    if params[:account_id]
      return started(@bank_account.reload.account) if @bank_account.use_account(params[:account_id])

      flash.now[:alert] = "I can't use that account any more, so choose another."
      @account = Account.new(name: @bank_account.label, kind: @bank_account.kind)
    else
      details = params.expect(account: [:name, :kind])
      details[:kind] = nil unless Account::MONEY_KINDS.key?(details[:kind])
      @account = @bank_account.open_account(name: details[:name], kind: details[:kind])
      return started(@account) if @account.persisted?
    end
    render :edit, status: :unprocessable_content
  end

  def fetch
    account = @bank_account.account
    return redirect_to(bank_connection_path(@bank_account.bank_connection), status: :see_other) unless account

    @bank_account.fetch_later(browser: browser_for_bank)
    redirect_to account_path(account), status: :see_other
  end

  # The button is on more than one page, which says how it's going.
  def fetch_all
    BankRound.new(Current.user).start(browser: browser_for_bank)
    redirect_back_or_to accounts_path, allow_other_host: false, status: :see_other
  end

  def destroy
    account = @bank_account.account
    @bank_account.stop
    redirect_to account ? account_path(account) : accounts_path, status: :see_other, notice: "I've stopped fetching payments for it. Everything that's already here stays."
  end

  private

  def find_bank_account
    @bank_account = BankAccount.joins(:bank_connection).where(bank_connections: {user_id: Current.user.id}).find(params[:id])
  end

  def needs_choosing
    if @bank_account.account
      redirect_to account_path(@bank_account.account), status: :see_other
    elsif !@bank_account.supported?
      redirect_to bank_connection_path(@bank_account.bank_connection), status: :see_other, alert: "I don't know that account's currency yet."
    end
  end

  def started(account)
    @bank_account.fetch_later(browser: browser_for_bank)
    redirect_to account_path(account), status: :see_other, notice: "I'm fetching payments for #{account.name}."
  end
end
