Rails.application.routes.draw do
  devise_for :users, defaults: { format: :json }, skip: :all
  mount Rswag::Ui::Engine => "/api-docs"
  mount Rswag::Api::Engine => "/api-docs"

  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      # --- Autenticação JWT ---
      devise_scope :user do
        post   "auth/login",  to: "auth/sessions#create"
        delete "auth/logout", to: "auth/sessions#destroy"
      end

      # --- Ingestão externa (autenticação via X-API-KEY) ---
      resources :events, only: [ :create ]

      # --- Mock Receiver para Desenvolvimento/Testes de Carga (Simula Salesforce, SAP, Webhooks) ---
      match "mock_receiver/*path", to: ->(env) {
        [ 200, { "Content-Type" => "application/json", "x-csrf-token" => "mock-csrf-token" }, [ '{"id":"mock_id_123","status":"success","success":true}' ] ]
      }, via: :all
      match "mock_receiver", to: ->(env) {
        [ 200, { "Content-Type" => "application/json", "x-csrf-token" => "mock-csrf-token" }, [ '{"id":"mock_id_123","status":"success","success":true}' ] ]
      }, via: :all

      # --- Painel Admin: Master (apenas customer_id == 1) ---
      resources :customers, only: [ :index, :create ]
      resources :users,     only: [ :create ]

      # --- Painel Admin: Operação do tenant (autenticação via JWT) ---
      resources :projects,     only: [ :index, :create ]
      resources :integrations, only: [ :index, :create ]
      resources :mappings,     only: [ :index, :create ]

      # --- Fase 2: Observabilidade (somente leitura + ação de retry) ---
      resources :events, only: [ :index, :show ] do
        member do
          post :retry   # POST /api/v1/events/:id/retry
        end
      end
      resources :jobs,       only: [ :index, :show ]
      resources :audit_logs, only: [ :index ]
    end
  end
end
