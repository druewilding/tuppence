# Bringing in a file of payments that the owner downloaded from their bank. Nothing goes in the ledger until they've seen
# what's in the file.
class FileImportsController < ApplicationController
  before_action :find_import, only: [:show, :update, :destroy]
  before_action :needs_to_be_waiting, only: [:show, :update, :destroy]
  before_action :find_next_files, only: [:new, :create]

  def new
  end

  def create
    file = params[:statement]
    return try_again("Choose a file first.") unless file.respond_to?(:read)
    return try_again("That file is too big.") if file.size > NatwestFile::MOST_BYTES

    redirect_to file_import_path(FileImport.start(user: Current.user, contents: file.read)), status: :see_other
  rescue NatwestFile::Unreadable => error
    try_again(error.message)
  end

  def show
    @account = Account.new(kind: "current")
  end

  def update
    @account = Account.new(kind: "current")
    if params[:account]
      details = params.expect(account: [:name, :kind])
      details[:kind] = nil unless Account::MONEY_KINDS.key?(details[:kind])
      @account = @import.open_account(name: details[:name], kind: details[:kind])
    elsif !@import.use_account(params[:account_id])
      flash.now[:alert] = "I can't use that account right now. If I'm still adding another file to it, wait until that's done."
    end
    # Or it already was, if they pressed the button twice.
    return redirect_to(account_path(@import.account), status: :see_other) if under_way?

    render :show, status: :unprocessable_content
  end

  def destroy
    @import.destroy!
    return redirect_to(account_path(@import.account), status: :see_other, notice: "I've forgotten that file. Any payments I'd already added stay.") if @import.account

    redirect_to accounts_path, status: :see_other, notice: "I've forgotten that file. Nothing has changed."
  end

  private

  def find_import
    @import = Current.user.file_imports.find(params[:id])
  end

  def find_next_files
    @next_files = NextFile.all(Current.user)
  end

  def needs_to_be_waiting
    redirect_to account_path(@import.account), status: :see_other if under_way?
  end

  def under_way? = @import.imported? || @import.importing?

  def try_again(problem)
    flash.now[:alert] = problem
    render :new, status: :unprocessable_content
  end
end
