# app/controllers/api/v1/mcp_controller.rb
require "json"

# Endpoint Streamable HTTP (JSON-RPC 2.0) para clientes MCP (Claude, Cursor, Antigravity).
# Autentica exclusivamente via AgentToken (`Authorization: Bearer pi_mcp_...`).
class Api::V1::McpController < ActionController::API
  before_action :authenticate_agent_token!

  # POST /api/v1/mcp
  def create
    payload = JSON.parse(request.raw_post)
    result  = Mcp::Server.new(agent_token: @current_agent_token).handle(payload)

    if result.nil?
      head :accepted
    else
      render json: result, status: :ok
    end
  rescue JSON::ParserError
    render json: { jsonrpc: "2.0", id: nil, error: { code: -32_700, message: "Parse error" } }, status: :bad_request
  end

  # GET /api/v1/mcp
  def show
    render json: {
      error:   "Método não permitido",
      message: "Use POST /api/v1/mcp com payload JSON-RPC 2.0 (Streamable HTTP)."
    }, status: :method_not_allowed
  end

  private

  def authenticate_agent_token!
    raw_token = request.headers["Authorization"]&.sub(/\ABearer\s+/i, "")&.strip
    @current_agent_token = AgentToken.authenticate(raw_token)
    return if @current_agent_token

    render json: {
      jsonrpc: "2.0",
      id:      nil,
      error:   { code: -32_001, message: "Token MCP ausente, inválido, expirado ou revogado." }
    }, status: :unauthorized
  end
end
