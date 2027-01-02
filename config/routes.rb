Rails.application.routes.draw do
  # Says whether Tuppence is running, for health checks.
  get "up" => "rails/health#show", :as => :rails_health_check

  # Where Claude and other AI apps talk to Tuppence.
  match "mcp", to: McpEndpoint.app, via: :all, format: false, as: :mcp

  # How they get in: /mcp says to look here first, then Doorkeeper takes over, at /oauth.
  match ".well-known/oauth-protected-resource/mcp", to: McpEndpoint.metadata_app, via: :all, format: false
  use_doorkeeper do
    controllers authorizations: "oauth/authorizations", tokens: "oauth/tokens"
    skip_controllers :applications, :authorized_applications, :token_info
  end
  resources :connected_apps, only: [:update, :destroy], path: "connected-apps"

  get "connect", to: "connect#show"
  patch "connect", to: "connect#update"

  # Claiming a new copy, signing in and getting back in. Strangers can reach these, /up, and what
  # apps need before they're let in. test/integration/private_by_default_test.rb has the list.
  resource :setup, only: [:show, :create] do
    post :options
  end
  get "sign-in", to: "sign_ins#new"
  post "sign-in", to: "sign_ins#create"
  post "sign-in/options", to: "sign_ins#options"
  get "recover", to: "recoveries#new"
  post "recover", to: "recoveries#create"

  delete "sign-out", to: "sessions#sign_out"
  resource :settings, only: [:show, :update]
  get "security", to: "security#show"
  resources :passkeys, only: [:new, :create, :edit, :update, :destroy] do
    post :options, on: :collection
  end
  resources :sessions, only: [:destroy] do
    delete :others, on: :collection
  end
  resource :recovery_codes, only: [:show, :create]
  resources :backups, only: [:index, :create]

  resources :accounts do
    member do
      post :close
      post :reopen
      post :star
      post :unstar
      get :delete
    end
  end
  # The bank sends the owner back to /banks/approved. EnableBanking.return_address has it too.
  resources :bank_connections, only: [:new, :create, :show, :destroy], path: "banks" do
    get :approved, on: :collection
    # Monzo has to be approved in its own app too.
    get :confirm, on: :member
    post :finish, on: :member
  end
  # Where Monzo sends the owner back to. Monzo.return_address has it too.
  get "monzo/approved", to: "bank_connections#approved", as: :monzo_approved
  resources :bank_accounts, only: [:edit, :update, :destroy], path: "bank-accounts" do
    post :fetch, on: :member
    # From all of them at once.
    post :fetch, on: :collection, action: :fetch_all
  end
  # Files of payments, for banks that can't be connected.
  resources :file_imports, only: [:new, :create, :show, :update, :destroy], path: "file-imports"
  resources :categories
  # Everyone the owner has paid. The id is a payment's, as shops are only worked out.
  resources :shops, only: [:index, :show]
  get "trends", to: "trends#show"
  get "bills-ahead", to: "bills_ahead#show"
  resources :rules, except: [:show]
  resources :rule_changes, only: [:destroy], path: "rule-changes"
  resources :sorting_changes, only: [:destroy], path: "sorting-changes"
  resources :name_changes, only: [:destroy], path: "name-changes"
  resources :note_changes, only: [:destroy], path: "note-changes"
  resources :about_changes, only: [:destroy], path: "about-changes"
  resources :transfer_changes, only: [:destroy], path: "transfer-changes"
  resources :movements, except: [:show], path: "money" do
    # It isn't a GET, as what the owner looks for would be in the address, and those end up in logs.
    post :find, on: :collection
    post :split, on: :member
  end
  resources :to_sort, only: [:index, :update], path: "to-sort"
  # Money that has been spent, or is about to be, but hasn't left an account yet.
  resources :expected_payments, except: [:show], path: "expected" do
    member do
      post :tick
      post :untick
      post :restore
    end
  end
  resources :transfers, only: [:index, :create, :destroy]
  # Money that builds up past payday.
  resources :buckets do
    resources :moves, only: [:new, :create], controller: "bucket_moves"
  end
  resources :bucket_changes, only: [:destroy], path: "bucket-changes"
  # From one payday to the next.
  resources :plans do
    patch "accounts/:account_id", action: :preview_account, as: :preview_account, on: :member
  end
  resources :plan_changes, only: [:destroy], path: "plan-changes"
  resources :unseen_accounts, except: [:index], path: "unseen-accounts"

  root "home#index"
end
