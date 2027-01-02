# Payments that the owner knows are coming, because they've spent the money or are about to.
class ExpectedPaymentsController < ApplicationController
  before_action :find_expected, except: [:index, :new, :create]
  # Only what's still waiting can be changed.
  before_action :still_waiting, only: [:edit, :update, :destroy, :tick]

  def index
    all = Current.user.expected_payments.includes(:account, :category, movement: {entries: :account, bank_transactions: :account})
    @waiting = all.waiting.oldest_first.to_a
    finder = ExpectedPaymentFinder.new(Current.user)
    @maybe = @waiting.to_h { |expected| [expected, finder.maybe(expected)] }
    @arrived = all.arrived_lately.to_a
    @removed = all.removed_lately.to_a
  end

  def new
    @accounts = accounts
    return redirect_to(new_account_path, alert: "First, tell me about an account for the money to leave.") if @accounts.empty?

    @expected = Current.user.expected_payments.new(paid_on: params[:paid_on].presence || Date.current, account_id: params[:account].presence || usual_account_id)
  end

  def create
    @expected = Current.user.expected_payments.new(expected_params)
    case SentForm.once(Current.user, key: params[:sent_key], contents: expected_params) { @expected.save }
    when :saved
      saved "I'm keeping #{@expected.name} in mind."
    when :again
      finish SentForm::AGAIN
    when :changed
      @expected.errors.add(:base, SentForm::CHANGED)
      show_form :new
    else
      show_form :new
    end
  end

  def edit
    @accounts = accounts
  end

  def update
    @expected.assign_attributes(note_untouched? ? expected_params.except(:note) : expected_params)
    @expected.save ? saved("Saved #{@expected.name}.") : show_form(:edit)
  end

  def destroy
    @expected.remove
    finish "I'm no longer expecting #{@expected.name}."
  end

  # The owner says which payment it was.
  def tick
    payment = Current.user.movements.find_by(id: params[:movement_id])
    return finish("Ticked off #{@expected.name}.") if payment && @expected.tick_off(payment)

    redirect_to expected_payments_path, status: :see_other, alert: "That payment has changed since you opened this page, so I haven't ticked anything off."
  end

  def untick
    @expected.untick
    finish "I'm still waiting for #{@expected.name}."
  end

  def restore
    @expected.restore
    look
    finish "I'm expecting #{@expected.name} again."
  end

  private

  def find_expected
    @expected = Current.user.expected_payments.find(params[:id])
  end

  def still_waiting
    redirect_to expected_payments_path, status: :see_other, alert: "#{@expected.name} isn't waiting any more, so I haven't changed anything." unless @expected.waiting?
  end

  def saved(notice)
    look
    finish @expected.reload.waiting? ? notice : "#{@expected.name} has already arrived, so I've ticked it off."
  end

  def show_form(page)
    @accounts = accounts
    render page, status: :unprocessable_content
  end

  # Its payment may be here already.
  def look = ExpectedPaymentFinder.new(Current.user).call

  # If the form was open on top of another page, that one is shown again.
  def finish(notice)
    return redirect_to(expected_payments_path, status: :see_other, notice:) unless turbo_frame_request?

    flash[:notice] = notice
    render turbo_stream: turbo_stream.refresh(request_id: nil, scroll: :preserve)
  end

  # With the one it's in, even if that has closed since.
  def accounts = Current.user.accounts.money.active.or(Current.user.accounts.money.where(id: @expected&.account_id)).order(:name).to_a

  # Where the last one was, or an account in the plan.
  def usual_account_id
    open = @accounts.map(&:id)
    [Current.user.expected_payments.order(id: :desc).first&.account_id, *Current.user.current_plan&.ordered_accounts&.map(&:id), *open].find { |id| open.include?(id) }
  end

  # An AI app may have written one since the form was opened, which stays if the owner left the note alone.
  def note_untouched?
    was = params.dig(:expected_payment, :note_was)
    !was.nil? && ExpectedPayment.same_note?(expected_params[:note], was)
  end

  def expected_params = params.expect(expected_payment: [:name, :amount, :account_id, :category_id, :paid_on, :note])
end
