class Event < ApplicationRecord
  belongs_to :project

  # Um evento pode referenciar múltiplos arquivos e ter várias tentativas de job [cite: 148, 151]
  has_many :event_files, dependent: :destroy
  has_many :jobs, dependent: :destroy

  # Lista de status válidos na pipeline [cite: 36, 82, 86]
  STATUSES = %w[PENDING PROCESSING SUCCESS FAILED DEAD_LETTER].freeze
  RETRYABLE_STATUSES = %w[FAILED DEAD_LETTER].freeze

  validates :external_id, presence: true
  validates :event_type, presence: true
  validates :payload, presence: true
  validates :status, presence: true, inclusion: { in: STATUSES }

  # Escopos úteis para o Dashboard do Portal Admin [cite: 47, 152]
  scope :pending, -> { where(status: "PENDING") }
  scope :processing, -> { where(status: "PROCESSING") }
  scope :failed, -> { where(status: "FAILED") }
  scope :dead_letter, -> { where(status: "DEAD_LETTER") }

  # Indica se o evento pode ser re-enfileirado manualmente ou via MCP.
  #
  # @return [Boolean]
  def retryable?
    RETRYABLE_STATUSES.include?(status)
  end
end
