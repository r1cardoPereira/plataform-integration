# app/controllers/api/v1/integrations_controller.rb
class Api::V1::IntegrationsController < Api::V1::AdminBaseController
  before_action :set_integration, only: [ :update, :destroy ]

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
    integration.credentials = integration_params[:credentials].to_unsafe_h if integration_params[:credentials].present?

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
    attrs[:name]        = integration_params[:name]        if integration_params.key?(:name)
    attrs[:active]      = integration_params[:active]      if integration_params.key?(:active)
    attrs[:system_type] = integration_params[:system_type] if integration_params.key?(:system_type)

    if integration_params[:credentials].present?
      @integration.credentials = integration_params[:credentials].to_unsafe_h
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

  # Executa o teste real de conexão e handshake de rede com o sistema de destino.
  #
  # Argumentos: params[:id]
  # Retorno: [JSON] status do handshake com latência e detalhes
  # Exceções/Erros: HTTP 404 se a integração não for encontrada
  def test_connection
    integration = Integration
      .joins(:project)
      .where(projects: { customer_id: current_customer.id })
      .find_by(id: params[:id])

    unless integration
      return render json: { error: "Integração não encontrada." }, status: :not_found
    end

    start_time = Time.current
    result = perform_real_handshake(integration)
    latency = ((Time.current - start_time) * 1000).round

    render json: {
      success:     result[:success],
      message:     result[:message],
      system_type: integration.system_type,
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
    params.require(:integration).permit(:name, :system_type, :project_id, :active, credentials: {})
  end

  def serialize_integration(integration)
    {
      id:          integration.id,
      name:        integration.name,
      system_type: integration.system_type,
      active:      integration.active,
      project_id:  integration.project_id,
      credentials: integration.credentials || {},
      created_at:  integration.created_at,
      updated_at:  integration.updated_at
    }
  end

  def perform_real_handshake(integration)
    creds = integration.credentials || {}
    case integration.system_type
    when "salesforce"
      connector = SalesforceConnector.new(integration, {}, nil)
      if connector.send(:can_refresh?)
        connector.send(:refresh_access_token!)
        integration.reload
        {
          success: true,
          message: "Autenticação e Handshake Salesforce confirmados via servidor oficial!",
          details: {
            instance_url: integration.credentials["instance_url"] || creds["instance_url"],
            auth_mode: connector.send(:auth_strategy).to_s,
            access_token_status: "Token de sessão obtido com sucesso"
          }
        }
      else
        {
          success: false,
          message: "Credenciais do Salesforce incompletas. Informe Usuário e Senha (ou Client ID e Secret).",
          details: { instance_url: creds["instance_url"] || "N/A" }
        }
      end
    when "sap"
      target_url = creds["base_url"].presence || creds["url"].presence
      if target_url.present?
        uri = URI.parse(target_url)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = (uri.scheme == "https")
        http.open_timeout = 5
        http.read_timeout = 5
        req = Net::HTTP::Get.new(uri.request_uri)
        resp = http.request(req)
        {
          success: resp.code.to_i < 500,
          message: "Servidor SAP respondeu com HTTP #{resp.code}",
          details: { target_url: target_url, http_code: resp.code }
        }
      else
        {
          success: false,
          message: "URL Base do SAP não configurada.",
          details: {}
        }
      end
    else
      target_url = creds["url"].presence || creds["instance_url"].presence
      if target_url.present?
        uri = URI.parse(target_url)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = (uri.scheme == "https")
        http.open_timeout = 5
        http.read_timeout = 5
        req = Net::HTTP::Get.new(uri.request_uri)
        req["Authorization"] = "Bearer #{creds['token']}" if creds["token"].present?
        resp = http.request(req)
        {
          success: resp.code.to_i < 500,
          message: "Endpoint Webhook respondeu com HTTP #{resp.code}",
          details: { target_url: target_url, http_code: resp.code }
        }
      else
        {
          success: false,
          message: "URL do Webhook não configurada.",
          details: {}
        }
      end
    end
  rescue StandardError => e
    {
      success: false,
      message: "Falha na comunicação com servidor externo: #{e.message}",
      details: { error: e.message }
    }
  end
end
