# The owner's plans for their money, from one payday to the next.
class PlansController < ApplicationController
  before_action :find_plan, only: [:show, :edit, :update, :destroy, :preview_account]

  # Straight to the current one, as that's nearly always what they're here for.
  def index
    current = Current.user.current_plan
    redirect_to current ? plan_path(current) : new_plan_path
  end

  # How it's going. Changing it is on a page of its own.
  def show
    @summaries = @plan.ordered_accounts.map { |account| PlanSummary.new(@plan, account) }
    @all_paid = !@plan.over? && PlanSummary.all_paid?(@summaries)
    @forgotten = @plan.over? ? [] : PlanSuggestions.new(@plan).forgotten
    @changes = @plan.plan_changes.newest_first.to_a
    @accounts = Current.user.accounts.index_by(&:id) if @changes.any?
  end

  def new
    prepare_to_start
    return redirect_to(new_account_path, alert: "First, tell me about an account to plan with.") if @accounts.empty?

    start = Plan.suggested_start(Current.user)
    @plan = Current.user.plans.new(starts_on: Date.current, ends_on: start.ends_on)
    @chosen = start.accounts.map(&:id)
  end

  def create
    details = params.expect(plan: [:ends_on, account_ids: []])
    @plan = Plan.start(Current.user, account_ids: details[:account_ids], ends_on: details[:ends_on])
    return redirect_to(edit_plan_path(@plan), notice: "Here's what I expect. Change anything you like.") if @plan.persisted?

    prepare_to_start
    @chosen = @plan.accounts.map(&:id)
    render :new, status: :unprocessable_content
  end

  def edit
    remember_what_was_seen
    show_plan
  end

  # Every button on the page saves everything on it, so that nothing that was typed is lost.
  def update
    remember_what_was_seen
    unless @plan.revise(**changes)
      show_plan
      return render(:edit, status: :unprocessable_content)
    end

    # Saving is for when they're happy with it. Every other button is part of changing it.
    what = params[:do].to_s
    redirect_to (what == "save") ? plan_path(@plan) : edit_plan_path(@plan), status: :see_other, notice: [finish(what), helpers.plan_kept_words(@plan)].compact.join(" ")
  end

  # What an account would bring if it joined. Nothing's saved until the owner says so, which is an ordinary save of the plan.
  def preview_account
    before = @plan.ordered_accounts.to_h { |account| [account, @plan.left(account)] }
    unless @plan.over?
      @plan.try_account(params[:account_id]) do |account|
        @account = account
        @others = before.reject { |other, left| @plan.left(other) == left }
        render
      end
    end
    redirect_to edit_plan_path(@plan), alert: "I can't add that account to this plan. It may be there already." unless performed?
  end

  def destroy
    @plan.destroy!
    redirect_to plans_path, status: :see_other, notice: "Deleted that plan. Your payments are just as they were."
  end

  private

  # Everything around the form for a new one.
  def prepare_to_start
    @accounts = Current.user.accounts.money.active.order(:name).to_a
    @balances = Account.balances(@accounts)
    @current = Current.user.current_plan
    @earlier = Current.user.plans.newest_first.includes(:accounts).to_a - [@current]
  end

  def find_plan
    @plan = Current.user.plans.find(params[:id])
  end

  # The latest change by an AI app that will be on the page. It's from before the lines are loaded, so that it can't be newer than them.
  def remember_what_was_seen
    @seen = @plan.plan_changes.maximum(:id).to_i
  end

  def show_plan
    # From the plan as it was saved, as what was typed may not make sense.
    @forgotten = PlanSuggestions.new(Plan.find(@plan.id)).forgotten.group_by(&:account)
  end

  def finish(what)
    way, key = what.split("-", 2)
    case way
    when "remove"
      line = @plan.lines.find_by(id: key)
      line&.destroy!
      line ? "Took out #{line.name}." : "Saved."
    when "remember"
      line = PlanSuggestions.new(@plan.reload).accept(key)
      line ? "Added #{line.name}." : "Saved."
    when "include"
      account = @plan.add_account(key) unless @plan.over?
      account ? "Added #{account.name}, with what I expect there. Change anything you like." : "Saved."
    when "exclude"
      account = @plan.remove_account(key) unless @plan.over?
      account ? "Removed #{account.name} from this plan." : "Saved."
    else
      "Saved."
    end
  end

  def changes
    details = params.expect(plan: [:ends_on, :seen, lines: {}, added: [:name, :amount, :account_id, :to_account_id]])
    # One that's being taken out doesn't need to make sense.
    way, key = params[:do].to_s.split("-", 2)
    removed = {"remove" => [key], "exclude" => @plan.lines.where(account_id: key).ids.map(&:to_s)}.fetch(way, [])
    lines = details[:lines].to_h.except(*removed).transform_values { |line| line.is_a?(Hash) ? line.slice("name", "amount", "times", "arriving", "paid", "arrived") : {} }
    {ends_on: details[:ends_on], lines:, added: details[:added].to_h.symbolize_keys, seen: details[:seen]&.to_i}
  end
end
