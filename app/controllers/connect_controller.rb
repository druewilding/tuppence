# How to connect Claude, or another AI app, to this copy of Tuppence.
class ConnectController < ApplicationController
  def show
    @only_on_this_computer = !on_its_own_address?
    @address = @only_on_this_computer ? local_address : mcp_url
  end

  private

  # Whether this page was opened at the host in the settings, and that host is somewhere other apps can reach.
  def on_its_own_address?
    host = Rails.configuration.x.tuppence.host.downcase
    host != "localhost" && request.host.downcase == host
  end

  # /mcp only answers to the host in the settings and to this computer. There's no HTTPS here, even in production,
  # where Rails assumes a proxy is handling it.
  def local_address
    mcp_url(protocol: "http", host: "localhost", port: request.raw_host_with_port[/:(\d+)\z/, 1])
  end
end
