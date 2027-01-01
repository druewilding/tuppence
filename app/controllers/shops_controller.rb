# Everyone the owner has paid, and every payment to each of them.
class ShopsController < ApplicationController
  ORDERS = {"often" => "Most often", "spent" => "Most spent"}.freeze
  PERIODS = {"3-months" => ["3 months", 3], "12-months" => ["12 months", 12], "always" => ["Everything", nil]}.freeze
  # How many payments are on a page.
  MOST = 50

  def index
    @order = params[:order].presence_in(ORDERS.keys) || "often"
    @period = params[:period].presence_in(PERIODS.keys) || "12-months"
    months = PERIODS.fetch(@period).last
    @shops = Shop.all(Current.user, days: (months&.months&.ago&.to_date)..)
  end

  # Any of its payments will do for the id.
  def show
    movement = Current.user.movements.find_by(id: params[:id])
    @shop = Shop.of(movement) if movement
    return redirect_to(shops_path, status: :see_other, alert: "That payment has changed, so choose the shop again.") unless @shop

    @month = MoneyMonth.parse_start(params[:month])
    @histories = @shop.histories(showing: @month || Date.current).select(&:any?)
    shop = @month ? @shop.during(@month.all_month) : @shop
    @last_page = [(shop.movement_ids.size / MOST.to_f).ceil, 1].max
    @page = params[:page].to_i.clamp(1, @last_page)
    @movements = shop.movements.offset((@page - 1) * MOST).limit(MOST).to_a
  end
end
