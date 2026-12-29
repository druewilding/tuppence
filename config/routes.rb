Rails.application.routes.draw do
  # Says whether Tuppence is running, for health checks.
  get "up" => "rails/health#show", :as => :rails_health_check

  root "home#index"
end
