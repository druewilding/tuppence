# What Doorkeeper builds the addresses that apps talk to on, rather than people. Nobody is signed in here.
class Oauth::EndpointController < ActionController::API
  rate_limit to: 60, within: 3.minutes, store: AttemptLimits::STORE, with: :too_many_requests

  private

  def too_many_requests
    response.headers["Retry-After"] = "180"
    render json: {error: "temporarily_unavailable"}, status: :too_many_requests
  end
end
