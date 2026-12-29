# Asks the owner whether to let an app in. Doorkeeper checks the request, and ApplicationController that it's the owner.
class Oauth::AuthorizationsController < Doorkeeper::AuthorizationsController
  include AttemptLimits

  # Or it would use Doorkeeper's.
  layout "application"

  rate_limit to: 20, within: 3.minutes, store: STORE, with: :too_many_requests
  before_action :allow_return_to_app, only: :new

  private

  # Nothing is approved without being asked, even an app that's been let in before.
  def skip_authorization? = false

  def can_authorize_response? = false

  # Answering sends the browser back to the app, which may send it on again, such as to a phone app. The security
  # policy counts all of that as sending a form, so this page can't say where its forms may go.
  def allow_return_to_app
    request.content_security_policy = request.content_security_policy.clone.tap { |policy| policy.form_action(false) }
  end

  # A page for the owner, where Doorkeeper would show them JSON.
  def redirect_or_render(answer)
    answer.redirectable? ? super : render_error_response(answer)
  end

  def too_many_requests
    flash.now[:alert] = "That's a lot of tries. Wait a few minutes, then connect the app again."
    render :error, status: :too_many_requests
  end
end
