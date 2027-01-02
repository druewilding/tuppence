# How the owner's money is doing. Everyone else sees what Tuppence is, and how to get their own.
class HomeController < ApplicationController
  open_to_everyone
  before_action :welcome, unless: :signed_in?

  def index
    @overview = Overview.new(Current.user)
    @banks_to_approve = Current.user.bank_connections.followed.order(:bank_name, :id).select(&:needs_approval?)
    @stuck = BankAccount.followed.includes(:account, :bank_connection).where(bank_connection: Current.user.bank_connections).order(:id).select(&:stuck?)
    @round = BankRound.new(Current.user)
    @files_due = NextFile.all(Current.user).select(&:due?)
  end

  private

  # Strangers can read this, so it never says anything about the owner or their money.
  def welcome
    User.exists? ? render(:welcome) : redirect_to(setup_path)
  end
end
