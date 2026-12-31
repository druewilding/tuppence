# What's different lately, and how each month compares with the ones before.
class TrendsController < ApplicationController
  def show
    @currencies = Trends.currencies(Current.user)
    return if @currencies.empty?

    currency = params[:currency].presence_in(@currencies) || @currencies.first
    @trends = Trends.new(Current.user, currency:, month: MoneyMonth.parse_start(params[:month]))
    @pace = SpendingPace.new(Current.user, currency:)
    @price_changes = PriceChange.all(Current.user, currency:)
  end
end
