Rails.application.routes.draw do
  devise_for :users, defaults: { format: :json }, skip: :all, controllers: {
    omniauth_callbacks: "api/v1/auth/omniauth_callbacks"
  }
  mount Rswag::Ui::Engine => "/api-docs"
  mount Rswag::Api::Engine => "/api-docs"

  root to: "rails/health#show"
  get "up"      => "rails/health#show", as: :rails_health_check
  get "health"  => "rails/health#show"
  get "metrics" => "metrics#show"

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      get "up",     to: "health#show"
      get "health", to: "health#show"
      get "ping",   to: "health#show"
      # --- Autenticação JWT & OmniAuth ---
      devise_scope :user do
        get    "auth/me",     to: "auth/me#show"
        post   "auth/login",  to: "auth/sessions#create"
        delete "auth/logout", to: "auth/sessions#destroy"
        get    "auth/google_oauth2", to: "auth/omniauth_callbacks#passthru", as: :user_google_oauth2_omniauth_authorize
        get    "auth/github",        to: "auth/omniauth_callbacks#passthru", as: :user_github_omniauth_authorize
        get    "auth/google_oauth2/callback", to: "auth/omniauth_callbacks#google_oauth2"
        post   "auth/google_oauth2/callback", to: "auth/omniauth_callbacks#google_oauth2"
        get    "auth/github/callback", to: "auth/omniauth_callbacks#github"
        post   "auth/github/callback", to: "auth/omniauth_callbacks#github"
      end

      # --- Onboarding pós-OAuth (1 campo: nome da organização) ---
      post "auth/onboarding", to: "auth/onboarding#create"

      # --- Conectores OAuth2 Enterprise (Salesforce / SAP) ---
      get "integrations/:id/oauth/authorize", to: "oauth_integrations#authorize_url"
      get "integrations/oauth/:provider/callback", to: "oauth_integrations#callback"

      # --- Mock Receiver para Desenvolvimento/Testes de Carga (Simula Salesforce, SAP, Webhooks) ---
      match "mock_receiver/*path", to: ->(env) {
        [ 200, { "Content-Type" => "application/json", "x-csrf-token" => "mock-csrf-token" }, [ '{"id":"mock_id_123","status":"success","success":true}' ] ]
      }, via: :all
      match "mock_receiver", to: ->(env) {
        [ 200, { "Content-Type" => "application/json", "x-csrf-token" => "mock-csrf-token" }, [ '{"id":"mock_id_123","status":"success","success":true}' ] ]
      }, via: :all

      # --- Ingestão externa (X-API-KEY) + Observabilidade admin (JWT) ---
      # Unificado: evita rotas duplicadas e named route imprevisível
      resources :events, only: [ :create, :index, :show ] do
        member do
          post :retry   # POST /api/v1/events/:id/retry
        end
      end

      # --- Painel Admin: Master (apenas master_admin role) ---
      resources :customers, only: [ :index, :create ]
      resources :users,     only: [ :index, :create ]

      # --- Painel Admin: Operação do tenant (autenticação via JWT) ---
      resources :connectors,   only: [ :index ]
      resources :projects,     only: [ :index, :create ]
      resources :integrations, only: [ :index, :create, :update, :destroy ] do
        member do
          post :test, to: "integrations#test_connection"
        end
      end
      resources :mappings,     only: [ :index, :create, :update, :destroy ]

      # --- Observabilidade ---
      resources :jobs,       only: [ :index, :show ]
      resources :audit_logs, only: [ :index ]

      # --- MCP Server & Tokens de Agentes IA ---
      resources :agent_tokens, only: [ :index, :create, :destroy ]
      post "mcp", to: "mcp#create"
      get  "mcp", to: "mcp#show"
    end
  end
end
