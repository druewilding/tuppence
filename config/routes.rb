Rails.application.routes.draw do
  # Says whether Tuppence is running, for health checks.
  get "up" => "rails/health#show", :as => :rails_health_check

  # Where Claude and other AI apps talk to Tuppence.
  match "mcp", to: McpEndpoint.app(host: Rails.configuration.x.tuppence.host), via: :all, format: false, as: :mcp

  get "connect", to: "connect#show"

  # Claiming a new copy, signing in and getting back in. These, /up and /mcp are all that strangers can reach.
  resource :setup, only: [:show, :create] do
    post :options
  end
  get "sign-in", to: "sign_ins#new"
  post "sign-in", to: "sign_ins#create"
  post "sign-in/options", to: "sign_ins#options"
  get "recover", to: "recoveries#new"
  post "recover", to: "recoveries#create"

  delete "sign-out", to: "sessions#sign_out"
  get "security", to: "security#show"
  resources :passkeys, only: [:new, :create, :edit, :update, :destroy] do
    post :options, on: :collection
  end
  resources :sessions, only: [:destroy] do
    delete :others, on: :collection
  end
  resource :recovery_codes, only: [:show, :create]

  root "home#index"
end
