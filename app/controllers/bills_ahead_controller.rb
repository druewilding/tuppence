# The quarterly and yearly bills for the year to come, in one currency at a time.
class BillsAheadController < ApplicationController
  def show
    @bills = BillsAhead.new(Current.user)
    @currency = params[:currency].presence_in(@bills.currencies) || @bills.currencies.first
  end
end
