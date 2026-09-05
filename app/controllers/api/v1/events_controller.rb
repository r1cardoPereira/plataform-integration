# app/controllers/api/v1/events_controller.rb
class Api::V1::EventsController < ActionController::API
  # POST /api/v1/events — ingestão externa via X-API-KEY (sem JWT)
  before_action :authenticate_project!, only: [ :create ]

  # GET /api/v1/events, GET /api/v1/events/:id, POST /api/v1/events/:id/retry — painel admin via JWT
  before_action :authenticate_user_jwt!, only: [ :index, :show, :retry ]

  attr_reader :current_project, :current_user

  # GET /api/v1/events
  # Lista eventos do tenant com filtros opcionais por status e event_type
  def index
    events = Event
      .joins(:project)
      .where(projects: { customer_id: current_user.customer_id })
      .order(created_at: :desc)

    events = events.where(status: params[:status])     if params[:status].present?
    events = events.where(event_type: params[:event_type]) if params[:event_type].present?

    render json: events.map { |e| serialize_event(e) }
  end

  # GET /api/v1/events/:id
  def show
    event = Event
      .joins(:project)
      .where(projects: { customer_id: current_user.customer_id })
      .find_by(id: params[:id])

    return render json: { error: "Evento não encontrado." }, status: :not_found unless event

    render json: serialize_event(event).merge(
      payload: event.payload,
      jobs: event.jobs.order(created_at: :desc).map { |j|
        { id: j.id, status: j.status, error_message: j.error_message, created_at: j.created_at }
      }
    )
  end

  # POST /api/v1/events/:id/retry
  def retry
    event = Event
      .joins(:project)
      .where(projects: { customer_id: current_user.customer_id })
      .find_by(id: params[:id])

    return render json: { error: "Evento não encontrado." }, status: :not_found unless event

    unless event.status == "FAILED"
      return render json: { error: "Apenas eventos com status FAILED podem ser reprocessados." },
                    status: :unprocessable_entity
    end

    event.update!(status: "PENDING")
    ProcessEventJob.perform_later(event.id)

    render json: { message: "Evento enfileirado para reprocessamento.", event_id: event.id }
  end

  # POST /api/v1/events — ingestão externa
  def create
    event = current_project.events.new(event_params)

    if event.save
      ProcessEventJob.perform_later(event.id)
      render json: {
        status:  event.status,
        message: "Evento recebido e encaminhado para a fila de processamento."
      }, status: :accepted
    else
      render json: { error: "Falha na validação", messages: event.errors.full_messages },
             status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    render json: {
      status:  "DUPLICATE",
      message: "Este external_id já foi processado anteriormente por este projeto."
    }, status: :conflict
  end

  private

  def authenticate_project!
    api_key = request.headers["X-API-KEY"]
    @current_project = Project.find_by(api_key: api_key)
    return if @current_project

    render json: { error: "Não autorizado", message: "X-API-KEY inválida ou ausente." },
           status: :unauthorized
  end

  def authenticate_user_jwt!
    token = request.headers["Authorization"]&.split(" ")&.last
    return unauthorized_jwt! if token.blank?

    payload = Warden::JWTAuth::TokenDecoder.new.call(token)
    @current_user = User.find_by(id: payload["sub"])
    unauthorized_jwt! unless @current_user
  rescue JWT::DecodeError, JWT::ExpiredSignature
    unauthorized_jwt!
  end

  def unauthorized_jwt!
    render json: { error: "Não autorizado", message: "Token JWT ausente ou inválido." },
           status: :unauthorized
  end

  def event_params
    permitted = params.require(:event).permit(:external_id, :event_type)
    permitted[:payload] = params.dig(:event, :payload).to_unsafe_h if params.dig(:event, :payload).present?
    permitted
  end

  def serialize_event(event)
    {
      id:          event.id,
      external_id: event.external_id,
      event_type:  event.event_type,
      status:      event.status,
      project_id:  event.project_id,
      created_at:  event.created_at,
      updated_at:  event.updated_at
    }
  end
end
