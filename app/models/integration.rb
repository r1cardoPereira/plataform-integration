class Integration < ApplicationRecord
  belongs_to :project
  has_many :mappings, dependent: :destroy

  SYSTEM_TYPES = %w[salesforce sap webhook supabase slack].freeze
  AUTH_TYPES = %w[api_key oauth2].freeze

  # Criptografia real via ActiveRecord::Encryption (AES-256-GCM).
  encrypts :credentials_ciphertext
  encrypts :oauth_client_secret
  encrypts :oauth_access_token
  encrypts :oauth_refresh_token

  validates :name, presence: true
  validates :system_type, presence: true, inclusion: { in: ->(_) { ConnectorRegistry.keys } }
  validates :auth_type, presence: true, inclusion: { in: AUTH_TYPES }
  validates :max_retries, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 10 }
  validates :retry_backoff_seconds, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 3600 }
  validates :dlq_webhook_url,
            format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]), message: "deve ser uma URL HTTP(S) válida" },
            allow_blank: true

  def oauth2?
    auth_type == "oauth2"
  end

  # Accessor de conveniência: lê/escreve como Hash Ruby, criptografando por baixo
  def credentials
    return {} if credentials_ciphertext.blank?

    raw = credentials_ciphertext
    raw.is_a?(Hash) ? raw : JSON.parse(raw)
  rescue JSON::ParserError
    {}
  end

  def credentials=(hash)
    self.credentials_ciphertext = hash.is_a?(String) ? hash : hash.to_json
  end

  # Mantém backward compatibility: 'encrypted_credentials' como alias legado
  alias_method :encrypted_credentials, :credentials
  alias_method :encrypted_credentials=, :credentials=

  # Escopo útil para listar apenas integrações prontas para uso
  scope :active, -> { where(active: true) }
end
