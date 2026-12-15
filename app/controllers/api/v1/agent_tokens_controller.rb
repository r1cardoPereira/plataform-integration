# app/controllers/api/v1/agent_tokens_controller.rb
# Gerencia tokens pessoais de agentes IA (PAT `pi_mcp_...`) escopados por tenant.
class Api::V1::AgentTokensController < Api::V1::AdminBaseController
  before_action :require_tenant_admin!

  # GET /api/v1/agent_tokens
  def index
    tokens = current_customer.agent_tokens.order(created_at: :desc)
    render json: tokens.map { |t| serialize_token(t) }
  end

  # POST /api/v1/agent_tokens
  def create
    permitted = agent_token_params
    scopes = Array(permitted[:scopes]).reject(&:blank?).presence || AgentToken::DEFAULT_SCOPES
    expires_at = parse_expires_at(permitted[:expires_in_days])

    token, raw_token = AgentToken.generate_for!(
      customer:   current_customer,
      user:       current_user,
      name:       permitted[:name],
      scopes:     scopes,
      expires_at: expires_at
    )

    record_audit!("agent_token_created", token, "Token MCP '#{token.name}' (#{token.token_prefix}...) emitido para agentes IA.")
    render json: serialize_token(token).merge(token: raw_token), status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: "Falha na validação", messages: e.record.errors.full_messages },
           status: :unprocessable_entity
  end

  # DELETE /api/v1/agent_tokens/:id
  def destroy
    token = current_customer.agent_tokens.find_by(id: params[:id])
    return render json: { error: "Token de agente não encontrado." }, status: :not_found unless token

    token.revoke!
    record_audit!("agent_token_revoked", token, "Token MCP '#{token.name}' (#{token.token_prefix}...) revogado.")
    render json: serialize_token(token), status: :ok
  end

  private

  def require_tenant_admin!
    return if current_user&.master_admin? || current_user&.admin_customer?

    render json: {
      error:   "Acesso negado",
      message: "Apenas administradores do tenant podem gerenciar tokens MCP."
    }, status: :forbidden
  end

  def agent_token_params
    params.require(:agent_token).permit(:name, :expires_in_days, scopes: [])
  end

  def parse_expires_at(days_raw)
    return nil if days_raw.blank?

    days = days_raw.to_i.clamp(1, 365)
    days.days.from_now
  end

  def record_audit!(action, token, message)
    AuditLog.create!(
      customer: current_customer,
      user:     current_user,
      event:    nil,
      action:   action,
      details:  {
        message:        message,
        agent_token_id: token.id,
        token_prefix:   token.token_prefix,
        scopes:         token.scopes
      }
    )
  end

  def serialize_token(token)
    {
      id:           token.id,
      name:         token.name,
      token_prefix: token.token_prefix,
      scopes:       token.scopes,
      active:       token.active?,
      expires_at:   token.expires_at,
      last_used_at: token.last_used_at,
      revoked_at:   token.revoked_at,
      created_at:   token.created_at
    }
  end
end
