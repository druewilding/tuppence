# How to connect Claude, or another AI app, to this copy of Tuppence.
class ConnectController < ApplicationController
  def show
    @address = Rails.configuration.x.mcp_url
    @only_on_this_computer = URI.parse(@address).host == "localhost"
  end
end
