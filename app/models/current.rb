# Who is asking, for the length of one request.
class Current < ActiveSupport::CurrentAttributes
  # An AI app has no session, so ToolAnswers keeps the one that's asking here instead.
  attribute :session, :waiting_for_other_side, :connected_app
  delegate :user, to: :session, allow_nil: true

  # What the owner still has to sort. One side of a transfer isn't, as Tuppence knows what it is. The menu and the page both
  # need this, so which ones those are is only worked out once.
  def to_sort
    self.waiting_for_other_side ||= TransferFinder.waiting_for_other_side(user)
    user.movements.merge(Movement.uncategorised(user)).where.not(id: waiting_for_other_side)
  end
end
