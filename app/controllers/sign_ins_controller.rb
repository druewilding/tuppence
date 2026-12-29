# Signing in with a passkey.
class SignInsController < ApplicationController
  include PasskeyChecks
  include AttemptLimits

  open_to_everyone
  limit_attempts page: :new, only: [:options, :create]
  before_action :skip_if_not_needed, only: :new

  def new
  end

  def options
    render_sign_in_options
  end

  def create
    if (passkey = verified_passkey)
      redirect_to sign_in(passkey.user, passkey:)
    else
      flash.now[:alert] = "I couldn't check that passkey. Have another go."
      render :new, status: :unprocessable_content
    end
  end

  private

  def skip_if_not_needed
    if signed_in?
      redirect_to root_path
    elsif User.none?
      redirect_to setup_path
    end
  end
end
