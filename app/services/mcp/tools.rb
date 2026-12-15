# app/services/mcp/tools.rb
module Mcp
  # Catálogo e executor de tools MCP com isolamento multi-tenant,
  # verificação de escopo por token e trilha obrigatória no AuditLog.
  class Tools
    class UnknownToolError < StandardError; end
    class ForbiddenScopeError < StandardError; end
    class NotFoundError < StandardError; end
    class InvalidStateError < StandardError; end

    DEFINITIONS = [
      {
        name:           "list_connectors",
        required_scope: "connectors:read",
        description:    "Lista o catálogo suportado pelo hub e as integrações do tenant com segredos mascarados.",
        inputSchema:    { type: "object", properties: {}, additionalProperties: false }
      },
      {
        name:           "test_connector",
        required_scope: "connectors:test",
        description:    "Executa handshake ativo de conectividade em uma integração do tenant e registra no AuditLog.",
        inputSchema:    {
          type:       "object",
          properties: { integration_id: { type: "string", description: "UUID da integração" } },
          required:   [ "integration_id" ]
        }
      },
      {
        name:           "list_events",
        required_scope: "events:read",
        description:    "Lista eventos ingeridos pelo tenant filtrando por status (PENDING, PROCESSING, SUCCESS, FAILED, DEAD_LETTER) ou event_type.",
        inputSchema:    {
          type:       "object",
          properties: {
            status:     { type: "string", enum: %w[PENDING PROCESSING SUCCESS FAILED DEAD_LETTER] },
            event_type: { type: "string" },
            limit:      { type: "integer", minimum: 1, maximum: 50 }
          }
        }
      },
      {
        name:           "inspect_event",
        required_scope: "events:read",
        description:    "Inspeciona payload JSON completo e histórico de jobs/despachos de um evento do tenant.",
        inputSchema:    {
          type:       "object",
          properties: { event_id: { type: "string", description: "UUID do evento" } },
          required:   [ "event_id" ]
        }
      },
      {
        name:           "retry_event",
        required_scope: "events:retry",
        description:    "Re-enfileira no Solid Queue um evento FAILED do tenant e registra a ação do agente no AuditLog.",
        inputSchema:    {
          type:       "object",
          properties: { event_id: { type: "string", description: "UUID do evento FAILED" } },
          required:   [ "event_id" ]
        }
      }
    ].freeze

    # Inicializa o executor vinculado ao token de agente autenticado.
    #
    # @param agent_token [AgentToken] token ativo do tenant
    def initialize(agent_token:)
      @agent_token = agent_token
      @customer    = agent_token.customer
    end

    # Retorna definições MCP apenas das tools permitidas pelos escopos do token.
    #
    # @return [Array<Hash>]
    def visible_definitions
      DEFINITIONS
        .select { |defn| @agent_token.allows?(defn[:required_scope]) }
        .map    { |defn| defn.slice(:name, :description, :inputSchema) }
    end

    # Localiza definição pelo nome da tool.
    #
    # @param name [String] nome da tool MCP
    # @return [Hash, nil]
    def find_definition(name)
      DEFINITIONS.find { |defn| defn[:name] == name.to_s }
    end

    # Valida existência, escopo e executa a tool solicitada pelo agente.
    #
    # @param name [String] nome da tool
    # @param arguments [Hash] argumentos JSON-RPC
    # @return [Hash] resultado estruturado
    def call(name, arguments = {})
      defn = find_definition(name)
      raise UnknownToolError, "Tool MCP desconhecida: '#{name}'." unless defn

      unless @agent_token.allows?(defn[:required_scope])
        raise ForbiddenScopeError, "Token sem permissão para '#{name}' (requer escopo '#{defn[:required_scope]}')."
      end

      args = arguments.is_a?(Hash) ? arguments.transform_keys(&:to_s) : {}

      case defn[:name]
      when "list_connectors" then execute_list_connectors
      when "test_connector"  then execute_test_connector(args)
      when "list_events"     then execute_list_events(args)
      when "inspect_event"   then execute_inspect_event(args)
      when "retry_event"     then execute_retry_event(args)
      end
    end

    private

    def execute_list_connectors
      integrations = Integration.joins(:project)
        .where(projects: { customer_id: @customer.id })
        .order(:name)

      {
        catalog:      ConnectorRegistry.catalog.map { |c| c.slice(:key, :label, :category, :description) },
        integrations: integrations.map { |i|
          {
            id:          i.id,
            name:        i.name,
            system_type: i.system_type,
            active:      i.active,
            project_id:  i.project_id,
            credentials: ConnectorRegistry.mask_credentials(i.system_type, i.encrypted_credentials)
          }
        }
      }
    end

    def execute_test_connector(args)
      integration = Integration.joins(:project)
        .where(projects: { customer_id: @customer.id })
        .find_by(id: args["integration_id"])
      raise NotFoundError, "Integração não encontrada neste tenant." unless integration

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result  = ConnectorRegistry.build(integration).test_connection!
      latency = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

      AuditLog.create!(
        customer: @customer,
        user:     @agent_token.user,
        event:    nil,
        action:   "mcp_test_connector",
        details:  {
          message:          "Agente '#{@agent_token.name}' testou conector '#{integration.name}' (#{result[:success] ? 'OK' : 'FALHA'})",
          agent_token_id:   @agent_token.id,
          agent_token_name: @agent_token.name,
          integration_id:   integration.id,
          success:          result[:success]
        }
      )

      { integration_id: integration.id, name: integration.name, system_type: integration.system_type, latency_ms: latency }.merge(result)
    end

    def execute_list_events(args)
      scope = Event.joins(:project).where(projects: { customer_id: @customer.id }).order(created_at: :desc)
      scope = scope.where(status: args["status"]) if args["status"].present?
      scope = scope.where(event_type: args["event_type"]) if args["event_type"].present?
      limit = (args["limit"].presence || 20).to_i.clamp(1, 50)

      {
        total:  scope.count,
        events: scope.limit(limit).map { |e| serialize_event(e) }
      }
    end

    def execute_inspect_event(args)
      event = scoped_event(args["event_id"])
      raise NotFoundError, "Evento não encontrado neste tenant." unless event

      serialize_event(event).merge(
        payload: event.payload,
        jobs:    event.jobs.order(created_at: :desc).map { |j|
          { id: j.id, status: j.status, error_message: j.error_message, created_at: j.created_at }
        }
      )
    end

    def execute_retry_event(args)
      event = scoped_event(args["event_id"])
      raise NotFoundError, "Evento não encontrado neste tenant." unless event
      raise InvalidStateError, "Apenas eventos FAILED ou DEAD_LETTER podem ser reprocessados (atual: #{event.status})." unless event.retryable?

      event.update!(status: "PENDING", retry_count: 0, dead_lettered_at: nil)
      ProcessEventJob.perform_later(event.id)

      AuditLog.create!(
        customer: @customer,
        user:     @agent_token.user,
        event:    event,
        action:   "mcp_retry_event",
        details:  {
          message:          "Agente '#{@agent_token.name}' re-enfileirou evento #{event.external_id}",
          agent_token_id:   @agent_token.id,
          agent_token_name: @agent_token.name,
          event_id:         event.id
        }
      )

      { event_id: event.id, external_id: event.external_id, status: "PENDING", message: "Evento re-enfileirado com sucesso." }
    end

    def scoped_event(event_id)
      Event.joins(:project).where(projects: { customer_id: @customer.id }).find_by(id: event_id)
    end

    def serialize_event(event)
      {
        id:               event.id,
        external_id:      event.external_id,
        event_type:       event.event_type,
        status:           event.status,
        retry_count:      event.retry_count,
        dead_lettered_at: event.dead_lettered_at,
        project_id:       event.project_id,
        created_at:       event.created_at
      }
    end
  end
end
