# How to connect Claude, or another AI app, to this copy of Tuppence.
class ConnectController < ApplicationController
  def show
    @address = Rails.configuration.x.mcp_url
    @allowed_apps = Rails.configuration.x.tuppence.allowed_apps
    uri = URI.parse(@address)
    @only_on_this_computer = uri.host == "localhost"
    # Apps can only connect at the port I was told about, though the rest of the site works at any.
    @wrong_port = @only_on_this_computer && request.port != uri.port
  end
end
