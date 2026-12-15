# app/models/agent_token.rb
require "digest"
require "securerandom"

# Token de acesso pessoal (PAT) escopado para agentes de IA operarem via MCP Server.
# Armazena apenas o resumo SHA-256 (`token_digest`) e o prefixo para exibição na UI.
class AgentToken < ApplicationRecord
  TOKEN_PREFIX = "pi_mcp_".freeze
  ALLOWED_SCOPES = %w[events:read events:retry connectors:read connectors:test].freeze
  DEFAULT_SCOPES = %w[events:read connectors:read].freeze

  belongs_to :customer
  belongs_to :user, optional: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :token_prefix, :token_digest, presence: true
  validates :token_digest, uniqueness: true
  validate :validate_scopes

  # Calcula o hash SHA-256 determinístico usado para persistência e busca segura.
  #
  # @param raw_token [String] token bruto em texto claro
  # @return [String] digest hexadecimal
  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end

  # Provisiona um novo token e retorna `[registro, token_bruto]` (token bruto nunca é salvo).
  #
  # @param customer [Customer] tenant proprietário
  # @param name [String] rótulo identificador do agente
  # @param user [User, nil] administrador emissor
  # @param scopes [Array<String>] escopos concedidos
  # @param expires_at [Time, nil] data opcional de expiração
  # @return [Array(AgentToken, String)]
  def self.generate_for!(customer:, name:, user: nil, scopes: DEFAULT_SCOPES, expires_at: nil)
    raw = "#{TOKEN_PREFIX}#{SecureRandom.hex(24)}"
    normalized_scopes = Array(scopes).map(&:to_s).uniq

    record = create!(
      customer:     customer,
      user:         user,
      name:         name.to_s.strip,
      token_prefix: raw[0, 15],
      token_digest: digest(raw),
      scopes:       normalized_scopes,
      expires_at:   expires_at
    )

    [ record, raw ]
  end

  # Valida o token Bearer recebido e atualiza `last_used_at` quando ativo.
  #
  # @param raw_token [String, nil] segredo enviado no header Authorization
  # @return [AgentToken, nil]
  def self.authenticate(raw_token)
    return nil unless raw_token.is_a?(String) && raw_token.start_with?(TOKEN_PREFIX)

    expected_digest = digest(raw_token)
    record = find_by(token_digest: expected_digest)
    return nil unless record
    return nil unless ActiveSupport::SecurityUtils.secure_compare(record.token_digest, expected_digest)
    return nil unless record.active?

    record.update_column(:last_used_at, Time.current)
    record
  end

  # @return [Boolean] true se o token foi revogado manualmente
  def revoked?
    revoked_at.present?
  end

  # @return [Boolean] true se o token ultrapassou a data de expiração
  def expired?
    expires_at.present? && expires_at <= Time.current
  end

  # @return [Boolean] true se o token pode autenticar chamadas MCP
  def active?
    !revoked? && !expired?
  end

  # Verifica se o token possui permissão explícita para o escopo exigido pela tool.
  #
  # @param scope [String, Symbol] nome do escopo
  # @return [Boolean]
  def allows?(scope)
    Array(scopes).include?(scope.to_s)
  end

  # Revoga o token imediatamente preservando o histórico para auditoria.
  #
  # @return [Boolean]
  def revoke!
    update!(revoked_at: Time.current)
  end

  private

  def validate_scopes
    unless scopes.is_a?(Array) && scopes.any? && scopes.all? { |s| s.is_a?(String) && ALLOWED_SCOPES.include?(s) }
      errors.add(:scopes, "deve conter ao menos um escopo válido (#{ALLOWED_SCOPES.join(', ')})")
    end
  end
end
