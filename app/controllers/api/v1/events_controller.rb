# app/controllers/api/v1/events_controller.rb
class Api::V1::EventsController < Api::V1::BaseController
  def create
    event = current_project.events.new(event_params)

    if event.save
      ProcessEventJob.perform_later(event.id)

      render json: {
        status: event.status,
        message: "Evento recebido com sucesso e encaminhado para a fila de processamento."
      }, status: :accepted
    else
      render json: { error: "Falha na validação", messages: event.errors.full_messages }, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    render json: {
      status: "DUPLICATE",
      message: "Este external_id já foi processado anteriormente por este projeto."
    }, status: :conflict
  end

  private

  def event_params
    # 1. Filtra os campos escalares padrão do topo da requisição
    permitted = params.require(:event).permit(:external_id, :event_type)

    # 2. Extração segura para JSONB: Usamos 'dig' para navegar até o payload sem disparar o filtro
    # e 'to_unsafe_h' para convertê-lo no Hash Ruby puro que o PostgreSQL espera receber.
    if params.dig(:event, :payload).present?
      permitted[:payload] = params.dig(:event, :payload).to_unsafe_h
    end

    permitted
  end
end
