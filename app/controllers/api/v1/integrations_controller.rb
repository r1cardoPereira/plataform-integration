# app/controllers/api/v1/integrations_controller.rb
# Controller de gerenciamento de integrações de saída do tenant autenticado.
class Api::V1::IntegrationsController < Api::V1::AdminBaseController
  before_action :set_integration, only: [ :update, :destroy, :test_connection ]

  # GET /api/v1/integrations
  def index
    integrations = Integration
      .joins(:project)
      .where(projects: { customer_id: current_customer.id })
      .order(created_at: :desc)

    render json: integrations.map { |i| serialize_integration(i) }
  end

  # POST /api/v1/integrations
  def create
    project = current_customer.projects.find_by(id: params.dig(:integration, :project_id))

    unless project
      return render json: { error: "Projeto não encontrado ou não pertence ao seu tenant." },
                    status: :not_found
    end

    integration = project.integrations.build(
      name:        integration_params[:name],
      system_type: integration_params[:system_type],
      active:      integration_params.fetch(:active, true)
    )
    integration.max_retries = integration_params[:max_retries] if integration_params.key?(:max_retries)
    integration.retry_backoff_seconds = integration_params[:retry_backoff_seconds] if integration_params.key?(:retry_backoff_seconds)
    integration.dlq_webhook_url = integration_params[:dlq_webhook_url] if integration_params.key?(:dlq_webhook_url)
    integration.credentials = integration_params[:credentials].to_unsafe_h if integration_params[:credentials].present?
    sync_oauth_columns(integration)

    if integration.save
      render json: serialize_integration(integration), status: :created
    else
      render json: { error: "Falha na validação", messages: integration.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  # PATCH /api/v1/integrations/:id
  def update
    attrs = {}
    attrs[:name]                  = integration_params[:name]                  if integration_params.key?(:name)
    attrs[:active]                = integration_params[:active]                if integration_params.key?(:active)
    attrs[:system_type]           = integration_params[:system_type]           if integration_params.key?(:system_type)
    attrs[:max_retries]           = integration_params[:max_retries]           if integration_params.key?(:max_retries)
    attrs[:retry_backoff_seconds] = integration_params[:retry_backoff_seconds] if integration_params.key?(:retry_backoff_seconds)
    attrs[:dlq_webhook_url]       = integration_params[:dlq_webhook_url]       if integration_params.key?(:dlq_webhook_url)

    if integration_params[:credentials].present?
      target_type = attrs[:system_type] || @integration.system_type
      @integration.credentials = ConnectorRegistry.merge_credentials(
        target_type,
        @integration.credentials,
        integration_params[:credentials].to_unsafe_h
      )
      sync_oauth_columns(@integration)
    end

    if @integration.update(attrs)
      render json: serialize_integration(@integration)
    else
      render json: { error: "Falha na validação", messages: @integration.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  # DELETE /api/v1/integrations/:id
  def destroy
    @integration.destroy!
    render json: { message: "Integração removida com sucesso." }
  rescue ActiveRecord::InvalidForeignKey
    render json: { error: "Não é possível remover uma integração com mapeamentos ativos." },
           status: :unprocessable_entity
  end

  # POST /api/v1/integrations/:id/test
  # Executa o teste real de conexão e handshake de rede delegando ao conector registrado.
  #
  # @return [JSON] status do handshake com latência e detalhes
  def test_connection
    start_time = Time.current
    result = ConnectorRegistry.build(@integration).test_connection!
    latency = ((Time.current - start_time) * 1000).round

    render json: {
      success:     result[:success],
      message:     result[:message],
      system_type: @integration.system_type,
      latency_ms:  latency,
      tested_at:   Time.current.iso8601,
      details:     result[:details] || {}
    }
  end

  private

  def set_integration
    @integration = Integration
      .joins(:project)
      .where(projects: { customer_id: current_customer.id })
      .find_by(id: params[:id])

    render json: { error: "Integração não encontrada." }, status: :not_found unless @integration
  end

  def integration_params
    params.require(:integration).permit(
      :name,
      :system_type,
      :project_id,
      :active,
      :max_retries,
      :retry_backoff_seconds,
      :dlq_webhook_url,
      credentials: {}
    )
  end

  def serialize_integration(integration)
    {
      id:                    integration.id,
      name:                  integration.name,
      system_type:           integration.system_type,
      active:                integration.active,
      project_id:            integration.project_id,
      max_retries:           integration.max_retries,
      retry_backoff_seconds: integration.retry_backoff_seconds,
      dlq_webhook_url:       integration.dlq_webhook_url,
      credentials:           ConnectorRegistry.mask_credentials(integration.system_type, integration.credentials || {}),
      created_at:            integration.created_at,
      updated_at:            integration.updated_at
    }
  end

  # Mantém colunas OAuth2 sincronizadas quando o conector usa fluxo oauth_webflow.
  def sync_oauth_columns(integration)
    return unless %w[salesforce sap].include?(integration.system_type)

    creds = integration.credentials || {}
    return unless creds["auth_strategy"] == "oauth_webflow"

    integration.auth_type = "oauth2"
    integration.instance_url = creds["instance_url"] if creds["instance_url"].present?
    integration.oauth_client_id = creds["client_id"] if creds["client_id"].present?
    if creds["client_secret"].present? && creds["client_secret"] != BaseConnector::MASK_PLACEHOLDER
      integration.oauth_client_secret = creds["client_secret"]
    end
  end
end
