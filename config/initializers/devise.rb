# config/initializers/devise.rb

# ==============================================================================
# 1. CLASSE DE SUPORTE PARA FALHAS EM MODO API
# ==============================================================================
class CustomFailureApp < Devise::FailureApp
  def respond
    if request.format == :json || request.headers["Accept"]&.include?("application/json")
      json_error_response
    else
      super
    end
  end

  private

  def json_error_response
    self.status = 401
    self.content_type = "application/json"
    self.response_body = {
      error: "Não autorizado",
      message: i18n_message
    }.to_json
  end
end

# ==============================================================================
# 2. CONFIGURAÇÃO CENTRAL DO DEVISE + JWT
# ==============================================================================
Devise.setup do |config|
  # Configuração obrigatória do remetente de e-mails do Devise
  config.mailer_sender = "no-reply@eventintegrationplatform.com"

  # Carrega o ORM do Active Record para o Rails
  require "devise/orm/active_record"

  # Define que o Devise operará estritamente em modo API (Stateless)
  config.navigational_formats = [ :json ]

  # Acopla a nossa classe de tratamento de erro customizada JSON
  config.warden do |manager|
    manager.failure_app = CustomFailureApp
  end

  # --- CONFIGURAÇÃO DO MOTOR DE JWT (TAREFA AUTH-002) ---
  config.jwt do |jwt|
    # Utiliza a chave secreta nativa do Rails para assinar os tokens
    jwt.secret = Rails.application.secret_key_base

    # Rota que vai disparar e injetar o token JWT no cabeçalho HTTP
    jwt.dispatch_requests = [
      [ "POST", %r{^/api/v1/auth/login$} ]
    ]

    # Rota que vai revogar o token inserindo-o na denylist
    jwt.revocation_requests = [
      [ "DELETE", %r{^/api/v1/auth/logout$} ]
    ]

    # Tempo de expiração do token (1 dia)
    jwt.expiration_time = 1.day.to_i
  end

  # --- CONFIGURAÇÃO OMNIAUTH SOCIAL LOGIN ---
  config.omniauth_path_prefix = "/api/v1/auth"
  OmniAuth.config.path_prefix = "/api/v1/auth"
  OmniAuth.config.allowed_request_methods = %i[post get]
  OmniAuth.config.silence_get_warning = true

  # Garante URL de callback consistente: usa API_URL quando configurado ou deriva dos headers do proxy/requisição
  OmniAuth.config.full_host = lambda do |env|
    if ENV["API_URL"].present?
      ENV["API_URL"].chomp("/")
    else
      req = Rack::Request.new(env)
      forwarded_proto = req.env["HTTP_X_FORWARDED_PROTO"]&.split(",")&.first&.strip&.downcase
      scheme = req.ssl? || forwarded_proto == "https" ? "https" : "http"
      host = req.env["HTTP_X_FORWARDED_HOST"]&.split(",")&.first&.strip || req.env["HTTP_HOST"] || "localhost:3000"
      "#{scheme}://#{host}"
    end
  end

  config.omniauth :google_oauth2,
                  ENV.fetch("GOOGLE_CLIENT_ID", "dummy_google_client_id"),
                  ENV.fetch("GOOGLE_CLIENT_SECRET", "dummy_google_client_secret"),
                  scope: "email,profile",
                  path_prefix: "/api/v1/auth"

  config.omniauth :github,
                  ENV.fetch("GITHUB_CLIENT_ID", "dummy_github_client_id"),
                  ENV.fetch("GITHUB_CLIENT_SECRET", "dummy_github_client_secret"),
                  scope: "user:email",
                  path_prefix: "/api/v1/auth"
end
