class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Browsers shouldn't keep copies of pages about someone's money.
  prepend_before_action :no_store

  private

  # For pages that are only about AI apps, which the owner can turn off.
  def require_ai_features
    return if Current.user.ai_features?

    redirect_to settings_path, status: :see_other, alert: "AI features are off, so apps can't connect to me. Turn them on here first, then try again."
  end
end
