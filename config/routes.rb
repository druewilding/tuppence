Rails.application.routes.draw do
  # Says whether Tuppence is running, for health checks.
  get "up" => "rails/health#show", :as => :rails_health_check

  # Where Claude and other AI apps talk to Tuppence.
  match "mcp", to: McpEndpoint.app(host: Rails.configuration.x.tuppence.host), via: :all, format: false, as: :mcp

  get "connect", to: "connect#show"

  root "home#index"
end
