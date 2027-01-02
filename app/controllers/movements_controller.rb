# Money in, money out and money moved between accounts.
class MovementsController < ApplicationController
  before_action :find_movement, only: [:edit, :update, :destroy, :split]

  def index
    show_month
  end

  # What the owner is looking for, from any month. Without Turbo, it's the whole page again.
  def find
    @search = MoneySearch.new(Current.user, params[:looking_for])
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.update("money-found", partial: "movements/found", locals: {search: @search}),
          turbo_stream.update("money-said", helpers.search_words(@search))
        ]
      end
      format.html do
        show_month
        render :index
      end
    end
  end

  def new
    return unless enough_accounts?

    @form = MovementForm.new(movement: new_movement, date: Date.current, account_id: params[:account].presence || last_account_id)
  end

  def create
    @movement = new_movement
    @form = MovementForm.new(movement: @movement, **form_params)
    case SentForm.once(Current.user, key: params[:sent_key], contents: [@movement.kind, form_params]) { @form.save }
    when :saved
      finish "Added #{@movement.name}."
    when :again
      @movement.date = @form.date
      finish SentForm::AGAIN
    when :changed
      @form.errors.add(:base, SentForm::CHANGED)
      render :new, status: :unprocessable_content
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
    @form = MovementForm.for(@movement)
  end

  def update
    return show_what_changed if params.key?(:kind) && params[:kind] != @movement.kind

    @form = MovementForm.new(movement: @movement, **form_params)
    if @form.save
      finish "Saved #{@movement.name}."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @movement.destroy
      finish "Deleted #{@movement.name}."
    else
      redirect_to edit_movement_path(@movement), status: :see_other, alert: @movement.errors[:base].first
    end
  end

  # The owner says that a transfer Tuppence joined up isn't one.
  def split
    if @movement.split(keep_apart: true)
      finish "That's money out and money in again."
    else
      redirect_to edit_movement_path(@movement), status: :see_other, alert: @movement.errors[:base].first
    end
  end

  private

  # How many of the latest names and notes from AI apps to show.
  CHANGES = 20

  def show_month
    @changes = Current.user.name_changes.newest_first.limit(CHANGES).to_a
    @note_changes = Current.user.note_changes.newest_first.limit(CHANGES).to_a
    @month = MoneyMonth.new(Current.user, start: MoneyMonth.parse_start(params[:month]))
    @any_accounts = Current.user.accounts.money.exists?
  end

  # If the form was open on top of another page, that one is shown again, in the same place. It wouldn't be without
  # `request_id`, as Turbo takes no notice of a page's own changes.
  def finish(notice)
    return redirect_to(month_path(@movement), status: :see_other, notice:) unless turbo_frame_request?

    flash[:notice] = notice
    render turbo_stream: turbo_stream.refresh(request_id: nil, scroll: :preserve)
  end

  # Starting balances are changed on their account's page instead.
  def find_movement
    @movement = Current.user.movements.by_hand.find(params[:id])
  end

  # The form was for another kind of movement, so what was typed no longer fits.
  def show_what_changed
    @form = MovementForm.for(@movement)
    @form.errors.add(:base, Movement::CHANGED)
    render :edit, status: :unprocessable_content
  end

  def new_movement
    kind = params[:kind].presence_in(MovementForm::KINDS) || "spending"
    Current.user.movements.new(kind:)
  end

  def form_params
    params.expect(movement: [:description, :date, :account_id, :to_account_id, :category_id, :category_was, :amount, :arriving, :note, :note_was]).to_h.symbolize_keys
  end

  def month_path(movement) = movements_path(month: movement.date.strftime("%Y-%m"))

  def enough_accounts?
    count = Current.user.accounts.money.active.count
    if count.zero?
      redirect_to new_account_path, alert: "First, tell me about an account for the money to be in."
    elsif count == 1 && params[:kind] == "transfer"
      redirect_to new_account_path, alert: "You need two accounts to move money between them. Add another one first."
    else
      return true
    end
    false
  end

  # Most people use the same account most of the time.
  def last_account_id
    Current.user.movements.by_hand.order(id: :desc).first&.money_entries&.first&.account_id
  end
end
