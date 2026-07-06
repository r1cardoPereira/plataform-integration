# app/controllers/api/v1/base_controller.rb
class Api::V1::BaseController < ActionController::API
  # Exige autenticação por padrão em todos os controladores herdeiros
  before_action :authenticate_project!

  # Permite expor qual projeto está a fazer a requisição atual
  attr_reader :current_project

  private

  def authenticate_project!
    # Captura a chave enviada no cabeçalho HTTP X-API-KEY
    api_key = request.headers["X-API-KEY"]
    @current_project = Project.find_by(api_key: api_key)

    # Se o projeto não for encontrado, barra a requisição imediatamente
    return if @current_project

    render json: {
      error: "Não autorizado",
      message: "X-API-KEY inválida, revogada ou ausente no cabeçalho."
    }, status: :unauthorized
  end
end
