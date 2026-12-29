class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Browsers shouldn't keep copies of pages about someone's money.
  prepend_before_action :no_store
end
