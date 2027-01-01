# Payments that look like the owner moving money between their own accounts, and what they've said about them.
class TransfersController < ApplicationController
  # How many of the latest things that AI apps have done to show.
  CHANGES = 10

  def index
    finder = TransferFinder.new(Current.user)
    @suggestions = finder.suggestions
    @one_sided = finder.one_sided
    @rules = Current.user.transfer_rules.includes(:from_account, :to_account, :transfer_change).order(:id).to_a
    @counts = Current.user.movements.where(transfer_rule: @rules).group(:transfer_rule_id).count
    @unseen = Current.user.accounts.unseen.order(:name).to_a
    @accounts = Current.user.accounts.money.index_by(&:id)
    @changes = Current.user.transfer_changes.newest_first.limit(CHANGES).includes(:transfer_rules).to_a
  end

  def create
    details = params.expect(transfer: [:from_account_id, :to_account_id, :leaving_words, :arriving_words, :accepted])
    accepted = details.delete(:accepted) == "true"
    from_account_id, to_account_id, leaving_words, arriving_words = details.values_at(:from_account_id, :to_account_id, :leaving_words, :arriving_words).map(&:to_s)
    rule = Current.user.transfer_rules.find_or_initialize_by(from_account_id:, to_account_id:, leaving_words:, arriving_words:)
    unless rule.update(accepted: rule.accepted || accepted)
      return redirect_to(transfers_path, status: :see_other, alert: "Something about those has changed, so I haven't done anything.")
    end

    redirect_to transfers_path, status: :see_other, notice: rule.accepted ? joined(TransferFinder.new(Current.user).join) : "I'll leave those as money out and money in."
  end

  # Forgets an answer, so that it can be given again.
  def destroy
    rule = Current.user.transfer_rules.find(params[:id])
    if rule.undo
      redirect_to transfers_path, status: :see_other, notice: "Undone."
    else
      redirect_to transfers_path, status: :see_other, alert: rule.errors[:base].first
    end
  end

  private

  def joined(count) = "Joined up #{helpers.pluralize(count, "transfer")}. I'll do the same with new ones."
end
