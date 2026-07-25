# app/controllers/api/v1/admin_base_controller.rb
#
# Controller base para todas as rotas do painel administrativo.
# Autenticação via JWT (Devise + devise-jwt), ao contrário do BaseController
# que autentica via X-API-KEY para ingestão externa de eventos.
#
class Api::V1::AdminBaseController < ActionController::API
  before_action :authenticate_user_jwt!

  attr_reader :current_user

  private

  def authenticate_user_jwt!
    @current_user = current_user_from_jwt
    return if @current_user

    render json: {
      error: "Não autorizado",
      message: "Token JWT ausente, expirado ou inválido."
    }, status: :unauthorized
  end

  # Extrai o usuário do token JWT enviado no header Authorization: Bearer <token>
  def current_user_from_jwt
    token = request.headers["Authorization"]&.split(" ")&.last
    return nil if token.blank?

    payload = Warden::JWTAuth::TokenDecoder.new.call(token)
    User.find_by(id: payload["sub"])
  rescue JWT::DecodeError, JWT::ExpiredSignature
    nil
  end

  # Restringe ação ao Master Admin (role :master_admin)
  def require_master_admin!
    return if current_user&.master_admin?

    render json: {
      error: "Acesso negado",
      message: "Esta ação requer privilégios de Master Admin."
    }, status: :forbidden
  end

  # Escopo do tenant atual — garante isolamento multitenant em todas as queries
  def current_customer
    @current_customer ||= current_user.customer
  end
end
