# The quarterly and yearly bills for the year to come.
class BillsAheadController < ApplicationController
  def show
    @bills = BillsAhead.new(Current.user)
  end
end
