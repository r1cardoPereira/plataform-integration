Rails.application.routes.draw do
  devise_for :users, defaults: { format: :json }, skip: :all
  mount Rswag::Ui::Engine => "/api-docs"
  mount Rswag::Api::Engine => "/api-docs"

  root to: "rails/health#show"
  get "up"     => "rails/health#show", as: :rails_health_check
  get "health" => "rails/health#show"

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      get "up",     to: ->(env) { [ 200, { "Content-Type" => "application/json" }, [ '{"status":"ok","message":"pong"}' ] ] }
      get "health", to: ->(env) { [ 200, { "Content-Type" => "application/json" }, [ '{"status":"ok","message":"pong"}' ] ] }
      get "ping",   to: ->(env) { [ 200, { "Content-Type" => "application/json" }, [ '{"status":"ok","message":"pong"}' ] ] }
      # --- Autenticação JWT ---
      devise_scope :user do
        post   "auth/login",  to: "auth/sessions#create"
        delete "auth/logout", to: "auth/sessions#destroy"
      end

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
      resources :users,     only: [ :create ]

      # --- Painel Admin: Operação do tenant (autenticação via JWT) ---
      resources :projects,     only: [ :index, :create ]
      resources :integrations, only: [ :index, :create, :update, :destroy ]
      resources :mappings,     only: [ :index, :create, :update, :destroy ]

      # --- Observabilidade ---
      resources :jobs,       only: [ :index, :show ]
      resources :audit_logs, only: [ :index ]
    end
  end
end
