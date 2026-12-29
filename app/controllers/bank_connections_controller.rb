# Asking the owner's bank to let Tuppence read their accounts, and what it said.
class BankConnectionsController < ApplicationController
  include BankVisits

  before_action :find_connection, only: [:show, :destroy]
  before_action :needs_a_source, only: [:create, :approved]

  def new
    show_banks
  end

  def create
    connection = BankConnection.start(user: Current.user, bank_name: params[:bank], country: params[:country], source:)
    return go_to_bank(connection) if connection

    show_banks("I can't find that bank, so choose one from the list.")
  rescue BankSource::Error => error
    show_banks(error.message)
  end

  # Where the bank sends the owner back to.
  def approved
    connection = Current.user.bank_connections.waiting_for(params[:state])
    if connection.nil?
      redirect_to new_bank_connection_path, alert: "I wasn't expecting that, or it took too long. Connect your bank again."
    elsif params[:code].blank?
      connection.destroy!
      redirect_to new_bank_connection_path(country: connection.country), alert: "#{connection.bank_name} didn't let me in, so nothing has changed."
    else
      connection.approve(params[:code], source:)
      connection.bank_accounts.each { |bank_account| bank_account.fetch_later(browser: browser_for_bank) }
      redirect_to bank_connection_path(connection), notice: "Connected to #{connection.bank_name}."
    end
  rescue BankSource::Error => error
    redirect_to new_bank_connection_path(country: connection.country), alert: error.message
  end

  def show
    @bank_accounts = @connection.bank_accounts.includes(:account).order(:label, :id)
  end

  def destroy
    @connection.disconnect(source:)
    redirect_to accounts_path, status: :see_other, notice: "Disconnected #{@connection.bank_name}. Everything that's already here stays."
  end

  private

  # The same one for the whole request, as it keeps track of how long the owner has waited.
  def source = @source ||= BankSource.current

  def find_connection
    @connection = Current.user.bank_connections.approved.find(params[:id])
  end

  # Its address comes from Enable Banking, never from the request.
  def go_to_bank(connection)
    redirect_to connection.approval_address, status: :see_other, allow_other_host: true
  end

  def needs_a_source
    redirect_to new_bank_connection_path, status: :see_other unless source
  end

  def show_banks(problem = nil)
    # The form's answer leads to the bank's site, which the security policy would stop.
    request.content_security_policy = request.content_security_policy.clone.tap { |policy| policy.form_action(false) }
    @country = params[:country].presence_in(BankConnection::COUNTRIES.keys)
    begin
      @banks = source.banks(@country).pluck("name").uniq.sort if @country && source
    rescue BankSource::Error => error
      problem ||= error.message
    end
    flash.now[:alert] = problem if problem
    render :new, status: problem ? :unprocessable_content : :ok
  end
end
