# How to connect Claude to this copy of Tuppence.
class ConnectController < ApplicationController
  def show
    @only_on_this_computer = request.host.in?(%w[localhost 127.0.0.1 ::1 [::1]])
  end
end
