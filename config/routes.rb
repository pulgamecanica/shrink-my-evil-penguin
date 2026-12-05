Rails.application.routes.draw do
  resource :session, only: %i[new create destroy]
  resource :onboarding, only: %i[show create], controller: "onboarding" do
    post :finish
  end

  resource :health, only: :show, controller: "health" do
    post :run
  end

  resource :browse, only: :show, controller: "browse" do
    post :rescan
  end

  resources :operations, only: %i[create show update] do
    post :start, on: :member
  end
  resources :shrinks, only: %i[index show] do
    member do
      post :cancel
      post :retry
      post :restart
      post :swap
    end
    collection do
      post :swap_all
      post :bulk
    end
  end
  resources :replacements, only: %i[new create] do
    collection do
      post :uploads
      patch "uploads/:token", action: :upload, as: :upload
    end
  end
  resources :presets, except: :show

  get "subtitles", to: "studio#index", as: :subtitles
  scope "studio/:id", controller: :studio, as: :studio do
    get "/", action: :show
    get :status
    get "tracks/:key", action: :track, as: :track
    get :peaks
    get "hls/*rest", action: :hls, as: :hls, format: false
    post :stop
    get :versions
    get "versions/:version_id", action: :version, as: :version
    post :versions, action: :save
  end
  get "docs/:page", to: "docs#show", as: :docs
  resource :appearance, only: %i[edit update], controller: "appearance"
  resource :telemetry, only: :show, controller: "telemetry"

  namespace :settings do
    get "/", to: redirect("settings/integrations") # relative, so it keeps a mount prefix
    resources :integrations, only: %i[index update], param: :kind do
      post :test, on: :member
    end
    resource :system, only: %i[edit update], controller: "system"
    resources :users, except: :show
  end

  mount MissionControl::Jobs::Engine, at: "/admin/jobs"

  get "up" => "rails/health#show", as: :rails_health_check

  root "browse#show"
end
