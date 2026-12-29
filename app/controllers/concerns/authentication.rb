# Every page needs the owner to be signed in, unless its controller says open_to_everyone.
module Authentication
  extend ActiveSupport::Concern

  # The session is kept in a cookie, which can't hold much. Apps that want to connect choose how long their address is.
  LONGEST_RETURN_TO = 1500

  included do
    before_action :resume_session, :require_sign_in
    helper_method :signed_in?
  end

  class_methods do
    def open_to_everyone(**options)
      skip_before_action :require_sign_in, **options
    end
  end

  private

  def signed_in? = Current.session.present?

  def resume_session
    Current.session = Session.find_by_token(cookies[sign_in_cookie])
    keep_signed_in(cookies[sign_in_cookie]) if Current.session&.used
  end

  def require_sign_in
    return if signed_in?

    remember_page if request.get? && request.format.html?
    redirect_to User.exists? ? sign_in_path : setup_path
  end

  # Where to go after signing in. It's the whole address, not only the path, as Rails won't redirect to another site.
  def remember_page
    # Measured as it's stored, since some characters take up more room there.
    if request.url.to_json.bytesize <= LONGEST_RETURN_TO
      session[:return_to] = request.url
    else
      session.delete(:return_to)
      flash[:alert] = "That address is too long for me to remember. Sign in, then open it or connect your app again."
    end
  end

  def sign_in(user, passkey: nil)
    return_to = session[:return_to]
    # A fresh session, so nothing from before signing in carries over.
    reset_session
    Current.session = Session.start(user:, passkey:, device: Device.name_for(request.user_agent))
    keep_signed_in(Current.session.token)
    return_to || root_url
  end

  def forget_sign_in
    Current.session&.destroy!
    Current.session = nil
    cookies.delete(sign_in_cookie, secure: Rails.configuration.force_ssl)
    reset_session
  end

  def keep_signed_in(token)
    cookies[sign_in_cookie] = {
      value: token,
      expires: Session::IDLE_LIMIT,
      httponly: true,
      same_site: :lax,
      secure: Rails.configuration.force_ssl
    }
  end

  def sign_in_cookie = Rails.configuration.x.sign_in_cookie
end
