# Asking a browser to make or use a passkey, and checking what it sends back. The webauthn gem does the cryptography.
#
# The browser's side is app/javascript/controllers/passkey_controller.js. It fetches the options, then sends the
# passkey's answer in the form's credential field.
module PasskeyChecks
  extend ActiveSupport::Concern

  private

  def render_creation_options(user_handle, exclude: [])
    render_options relying_party.options_for_registration(
      user: {id: user_handle, name: "Tuppence", display_name: "Tuppence"},
      exclude:,
      # Kept on the device, so signing in needs no username, and always behind a fingerprint, face or PIN.
      authenticator_selection: {resident_key: "required", user_verification: "required"}
    )
  end

  def render_sign_in_options
    render_options relying_party.options_for_authentication(user_verification: "required")
  end

  # What to store about a new passkey, or nil if it doesn't check out.
  def new_passkey_attributes
    check_passkey do |credential, challenge|
      passkey = relying_party.verify_registration(credential, challenge, user_verification: true)
      {credential_id: passkey.id, public_key: passkey.public_key, sign_count: passkey.sign_count}
    end
  end

  # The passkey that just signed the challenge, or nil if it doesn't check out.
  def verified_passkey
    check_passkey do |credential, challenge|
      answer, passkey = relying_party.verify_authentication(credential, challenge, user_verification: true) do |found|
        Passkey.find_by!(credential_id: found.id)
      end
      next unless answer.user_handle == passkey.user.passkey_handle

      passkey.update!(sign_count: answer.sign_count, last_used_at: Time.current)
      passkey
    end
  end

  def render_options(options)
    PasskeyChallenge.remember(options.challenge)
    session[:passkey_challenge] = options.challenge
    render json: options
  end

  # Anyone can send anything here, and the gem raises all sorts when it can't read it. None of it signs anyone in.
  def check_passkey
    challenge = session.delete(:passkey_challenge)
    return unless PasskeyChallenge.use(challenge)

    yield JSON.parse(params[:credential].to_s), challenge
  rescue => error
    logger.warn("A passkey was refused: #{error.class}")
    nil
  end

  # Passkeys only work at the address in the settings, so one made here is no use to a site pretending to be this one.
  def relying_party
    host = Rails.configuration.x.tuppence.host.downcase
    origin = (host == "localhost") ? "http://localhost#{request.port_string}" : "https://#{host}"
    WebAuthn::RelyingParty.new(allowed_origins: [origin], id: host, name: "Tuppence")
  end
end
