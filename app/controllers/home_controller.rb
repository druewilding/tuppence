class HomeController < ApplicationController
  def index
    @overview = Overview.new(Current.user)
    @banks_to_approve = Current.user.bank_connections.followed.order(:bank_name, :id).select(&:needs_approval?)
    @stuck = BankAccount.followed.includes(:account, :bank_connection).where(bank_connection: Current.user.bank_connections).order(:id).select(&:stuck?)
    @files_due = NextFile.all(Current.user).select(&:due?)
  end
end
