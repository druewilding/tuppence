# Getting back in without a passkey, using a recovery code or one made on the server.
class RecoveriesController < ApplicationController
  include AttemptLimits

  open_to_everyone
  limit_attempts page: :new, only: :create

  def new
  end

  def create
    user = User.first
    if user && OneTimeCode.redeem(:recovery, params[:code])
      sign_in(user)
      redirect_to security_path, notice: "You're back! That code is used up. Add a new passkey now, and remove any you've lost."
    else
      flash.now[:alert] = "That code isn't right, or it has been used or replaced."
      render :new, status: :unprocessable_content
    end
  end
end
