Rails.application.routes.draw do
  # First-run setup wizard (configures the instance + creates the first admin).
  resource :setup, only: %i[show create], controller: "setup"

  devise_for :users, controllers: { registrations: "users/registrations" }

  resources :activities do
    member do
      post :reprocess
      get :shadow_grid # terrain grid JSON for the animated shadow overlay
    end
    resource :share, only: %i[create destroy], controller: "activity_shares"
  end

  # Public read-only share link (unguessable token; no auth).
  get "shared/:token", to: "shared_activities#show", as: :shared_activity
  resource :profile, only: %i[edit update]
  # Post-signup onboarding: new accounts must provide weight + heart rates here
  # before the rest of the app unlocks (see ApplicationController#require_onboarding).
  resource :onboarding, only: %i[show update], controller: "onboarding"
  get "dashboard", to: "dashboard#show"

  # Admin area — instance settings, user management, and system status. Every
  # action is admin-gated by Admin::BaseController.
  namespace :admin do
    root to: "dashboard#show"
    resource :settings, only: %i[edit update]
    resource :email, only: %i[edit update], controller: "email"
    resource :shade, only: %i[edit update], controller: "shade"
    resource :integrations, only: %i[edit update]
    resources :users, only: %i[index destroy] do
      member do
        patch :promote
        patch :demote
        patch :confirm
        patch :unlock
      end
    end
  end

  # Personal route heatmap — all of the signed-in user's tracks on one map.
  get "heatmap", to: "heatmap#show"

  # Map of every activity's start point — clickable pins linking to each activity.
  get "map", to: "map#show"

  # Connected providers (Garmin/Suunto) + Strava bulk-export import.
  get "integrations", to: "integrations/connections#index", as: :integrations
  namespace :integrations do
    resources :connections, only: :destroy
  end
  resources :strava_imports, only: %i[new create show]

  # OmniAuth callback (provider redirects back here) and failure phase. The
  # request phase (POST /auth/:provider) is handled by the OmniAuth middleware.
  match "/auth/:provider/callback", to: "integrations/connections#callback",
        via: %i[get post], as: :integration_callback
  get "/auth/failure", to: "integrations/connections#failure"

  # Provider push notifications (unauthenticated, server-to-server).
  post "webhooks/:provider", to: "integrations/webhooks#create",
       as: :integration_webhook, constraints: { provider: /garmin|suunto/ }

  # Health check (DB + Redis ping), for load balancers / uptime monitors.
  get "up", to: "health#show"

  require "sidekiq/web"
  require "sidekiq/cron/web"
  authenticate :user, ->(u) { u.respond_to?(:admin?) && u.admin? } do
    mount Sidekiq::Web => "/sidekiq"
  end

  # Signed-in users land on their dashboard; everyone else sees the landing page.
  authenticated :user do
    root to: "dashboard#show", as: :authenticated_root
  end
  root to: "pages#home"
end
