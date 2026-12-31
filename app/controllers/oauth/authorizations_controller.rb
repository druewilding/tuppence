# Asks the owner whether to let an app in. Doorkeeper checks the request, and ApplicationController that it's the owner.
class Oauth::AuthorizationsController < Doorkeeper::AuthorizationsController
  include AttemptLimits

  # Or it would use Doorkeeper's.
  layout "application"

  rate_limit to: 20, within: 3.minutes, store: STORE, with: :too_many_requests
  before_action :require_ai_features
  before_action :allow_return_to_app, only: :new
  before_action :leave_out_what_was_not_ticked, only: :create
  helper_method :optional_scopes

  private

  # Nothing is approved without being asked, even an app that's been let in before.
  def skip_authorization? = false

  def can_authorize_response? = false

  # What the owner can say no to while still letting the app in. An app that can't read has no use for it. Doorkeeper
  # refuses anything else.
  def optional_scopes
    scopes = params[:scope].to_s.split
    scopes.include?(McpEndpoint::SCOPE) ? scopes & McpEndpoint::OPTIONAL_SCOPES : []
  end

  def leave_out_what_was_not_ticked
    left_out = optional_scopes - Array(params[:also])
    params[:scope] = (params[:scope].split - left_out).join(" ") if left_out.any?
  end

  # Doorkeeper calls this once the owner has said yes, before the app hears about it. Seeing names isn't a scope, as the
  # owner can change it later without connecting the app again.
  def after_successful_authorization(context)
    context.issued_token.connected_app.update!(sees_names: true) if params[:sees_names] == "1"
    super
  end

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
