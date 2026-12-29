# Claiming a new copy of Tuppence. It needs a code made on the server, and closes for good once there's an owner.
class SetupsController < ApplicationController
  include PasskeyChecks
  include AttemptLimits

  open_to_everyone
  before_action :close_once_claimed
  limit_attempts page: :show, only: [:options, :create]

  WRONG_CODE = "That setup code isn't right, or it has expired."

  def show
  end

  def options
    return render json: {error: WRONG_CODE}, status: :unprocessable_content unless OneTimeCode.valid_code?(:setup, params[:code])

    session[:passkey_handle] = WebAuthn.generate_user_handle
    render_creation_options session[:passkey_handle]
  end

  def create
    passkey = new_passkey_attributes
    return try_again("That passkey didn't work. Have another go.") unless passkey

    user = User.claim!(
      code: params[:code],
      passkey_handle: session.delete(:passkey_handle),
      passkey: passkey.merge(name: Device.name_for(request.user_agent))
    )
    sign_in(user, passkey: user.passkeys.first)
    redirect_to security_path, notice: "I'm all yours! Now save some recovery codes, in case you lose your passkey."
  rescue User::WrongCode
    try_again WRONG_CODE
  rescue User::AlreadyClaimed
    close_once_claimed
  end

  private

  def close_once_claimed
    return unless User.exists?

    if action_name == "options"
      render json: {error: "I already have an owner."}, status: :forbidden
    else
      redirect_to sign_in_path
    end
  end

  def try_again(message)
    flash.now[:alert] = message
    render :show, status: :unprocessable_content
  end
end
