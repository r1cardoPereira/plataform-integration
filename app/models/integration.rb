class Integration < ApplicationRecord
  belongs_to :project
  has_many :mappings, dependent: :destroy

  # Lista de sistemas suportados no MVP da plataforma
  SYSTEM_TYPES = %w[salesforce sap webhook].freeze

  # Criptografia real via ActiveRecord::Encryption (AES-256-GCM).
  # Os dados são armazenados na coluna 'credentials_ciphertext' como texto opaco.
  # O accessor 'credentials' transparentemente encripta/decripta no acesso ao modelo.
  encrypts :credentials_ciphertext

  validates :name, presence: true
  validates :system_type, presence: true, inclusion: { in: SYSTEM_TYPES }
  validates :credentials_ciphertext, presence: true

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
