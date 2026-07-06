class Mapping < ApplicationRecord
  belongs_to :integration

  validates :name, presence: true
  validates :event_type, presence: true
  validates :rules, presence: true

  # Garante que não tenhamos regras vazias acidentais
  validate :rules_cannot_be_empty

  private

  def rules_cannot_be_empty
    if rules.blank? || rules == {}
      errors.add(:rules, "precisam conter pelo menos uma regra de mapeamento de campos")
    end
  end
end
