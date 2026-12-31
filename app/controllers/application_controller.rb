class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Browsers shouldn't keep copies of pages about someone's money.
  prepend_before_action :no_store

  # After signing in is checked, so that being sent to sign in still remembers the page.
  before_action :leave_session_alone, if: :loaded_early?

  private

  # Turbo loads a page as soon as the pointer rests on its link, often while something else is being saved.
  def loaded_early? = request.headers["X-Sec-Purpose"] == "prefetch"

  # The session is a cookie, so whichever answer comes last decides what's in it. An early page's is from before the save, and
  # would lose what the save had to say. Without a token in it yet, the page's forms need it to be kept.
  def leave_session_alone
    request.session_options[:skip] = true if session.key?(:_csrf_token)
  end

  # For pages that are only about AI apps, which the owner can turn off.
  def require_ai_features
    return if Current.user.ai_features?

    redirect_to settings_path, status: :see_other, alert: "AI features are off, so apps can't connect to me. Turn them on here first, then try again."
  end
end
