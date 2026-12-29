# The owner's passkeys, recovery codes and signed-in browsers.
class SecurityController < ApplicationController
  def show
    @passkeys = Current.user.passkeys.order(:created_at)
    @recovery_codes_left = OneTimeCode.saved.count
    @sessions = Current.user.sessions.active.order(last_used_at: :desc)
  end
end
