class Integration < ApplicationRecord
  belongs_to :project
  has_many :mappings, dependent: :destroy

  # Lista de sistemas suportados no MVP da plataforma
  SYSTEM_TYPES = %w[salesforce sap webhook].freeze

  validates :name, presence: true
  validates :system_type, presence: true, inclusion: { in: SYSTEM_TYPES }
  validates :encrypted_credentials, presence: true

  # Escopo útil para listar apenas integrações prontas para uso
  scope :active, -> { where(active: true) }
end
