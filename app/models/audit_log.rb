class AuditLog < ApplicationRecord
  belongs_to :customer
  belongs_to :event, optional: true
  # user é opcional porque ações automatizadas da própria plataforma não têm um usuário humano associado
  belongs_to :user, optional: true

  validates :action, presence: true
  validates :details, presence: true
end
