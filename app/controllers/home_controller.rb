class HomeController < ApplicationController
  def index
    @balances = Current.user.balances
  end
end
