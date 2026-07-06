# app/controllers/api/v1/events_controller.rb
class Api::V1::EventsController < Api::V1::BaseController
  def create
    # No futuro (Fase 3), este payload será guardado no banco e enviado para o Sidekiq/SolidQueue.
    # Por agora, validamos o sucesso da autenticação retornando o status PENDING do MVP.
    render json: {
      status: "PENDING",
      message: "Evento autenticado com sucesso e encaminhado para processamento assíncrono."
    }, status: :ok
  end
end
