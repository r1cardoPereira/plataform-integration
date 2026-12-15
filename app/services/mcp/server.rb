# app/services/mcp/server.rb
require "json"

module Mcp
  # Dispatcher JSON-RPC 2.0 (Streamable HTTP) compatível com a especificação MCP.
  class Server
    PROTOCOL_VERSION = "2025-03-26".freeze
    SERVER_INFO = { name: "platform-integration-mcp", version: "1.0.0" }.freeze

    # Inicializa o servidor MCP para o token de agente autenticado.
    #
    # @param agent_token [AgentToken] token ativo do tenant
    def initialize(agent_token:)
      @tools = Mcp::Tools.new(agent_token: agent_token)
    end

    # Processa uma mensagem JSON-RPC 2.0 e retorna resposta ou `nil` para notificações.
    #
    # @param payload [Hash] corpo decodificado da requisição
    # @return [Hash, nil]
    def handle(payload)
      unless payload.is_a?(Hash) && payload["jsonrpc"] == "2.0" && payload["method"].is_a?(String)
        return error_response(payload.is_a?(Hash) ? payload["id"] : nil, -32_600, "Invalid Request")
      end

      id     = payload["id"]
      method = payload["method"]
      params = payload["params"].is_a?(Hash) ? payload["params"] : {}

      return nil if method.start_with?("notifications/") && id.nil?

      result = dispatch_method(method, params)
      success_response(id, result)
    rescue Tools::UnknownToolError => e
      error_response(id, -32_602, e.message)
    rescue Tools::ForbiddenScopeError => e
      error_response(id, -32_003, e.message)
    rescue MethodNotFoundError => e
      error_response(id, -32_601, e.message)
    end

    private

    class MethodNotFoundError < StandardError; end

    def dispatch_method(method, params)
      case method
      when "initialize"
        { protocolVersion: PROTOCOL_VERSION, capabilities: { tools: {} }, serverInfo: SERVER_INFO }
      when "ping"
        {}
      when "tools/list"
        { tools: @tools.visible_definitions }
      when "tools/call"
        execute_tool_call(params)
      else
        raise MethodNotFoundError, "Método JSON-RPC não suportado: '#{method}'."
      end
    end

    def execute_tool_call(params)
      data = @tools.call(params["name"], params["arguments"] || {})
      {
        content: [ { type: "text", text: JSON.pretty_generate(data) } ],
        isError: false
      }
    rescue Tools::NotFoundError, Tools::InvalidStateError => e
      {
        content: [ { type: "text", text: e.message } ],
        isError: true
      }
    end

    def success_response(id, result)
      { jsonrpc: "2.0", id: id, result: result }
    end

    def error_response(id, code, message)
      { jsonrpc: "2.0", id: id, error: { code: code, message: message } }
    end
  end
end
