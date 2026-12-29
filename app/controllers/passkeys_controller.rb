# Adding, renaming and removing the owner's passkeys.
class PasskeysController < ApplicationController
  include PasskeyChecks

  before_action :find_passkey, only: [:edit, :update, :destroy]

  def new
    @passkey = Passkey.new
  end

  def options
    # Before the device makes a passkey, as one that isn't saved here would stay on the device, not working.
    passkey = Passkey.new(name: params.dig(:passkey, :name)).tap(&:validate)
    if passkey.errors[:name].any?
      return render json: {error: passkey.errors.full_messages_for(:name).first}, status: :unprocessable_content
    end

    render_creation_options Current.user.passkey_handle, exclude: Current.user.passkeys.pluck(:credential_id)
  end

  def create
    @passkey = Current.user.passkeys.new(name: params.expect(passkey: [:name])[:name])
    attributes = new_passkey_attributes
    flash.now[:alert] = "That passkey didn't work. Have another go." unless attributes

    if attributes && @passkey.update(attributes)
      redirect_to security_path, notice: "Added #{@passkey.name}."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @passkey.update(params.expect(passkey: [:name]))
      redirect_to security_path, notice: "Renamed to #{@passkey.name}."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @passkey.remove(keep_session: Current.session)
      redirect_to security_path, status: :see_other, notice: "Removed #{@passkey.name}, and signed out anything that used it."
    else
      redirect_to security_path, status: :see_other, alert: "That's your only passkey. Add another before removing it."
    end
  end

  private

  def find_passkey
    @passkey = Current.user.passkeys.find(params[:id])
  end
end
