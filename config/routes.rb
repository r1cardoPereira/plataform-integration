Rails.application.routes.draw do
  # Configuração base do Devise para responder apenas em JSON
  # 'skip: :all' permite-nos criar os endpoints customizados de login/logout controlados via JWT
  devise_for :users, defaults: { format: :json }, skip: :all
  mount Rswag::Ui::Engine => "/api-docs"
  mount Rswag::Api::Engine => "/api-docs"

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # --- ESCOPO DA NOSSA PLATAFORMA ---
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      # Mapeamento manual das rotas do Devise apontando para o nosso controller de API customizado
      devise_scope :user do
        post "auth/login", to: "auth/sessions#create"
        delete "auth/logout", to: "auth/sessions#destroy"
      end
      # --- ROTA DA TAREFA AUTH-004 (Ingestão via API Key) ---
      resources :events, only: [ :create ]
    end
  end
  # Defines the root path route ("/")
  # root "posts#index"
end
