class User < ApplicationRecord
  # Módulos essenciais do Devise + Ativação do JWT
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :jwt_authenticatable, jwt_revocation_strategy: JwtDenylist

  # Perfis de acesso: regular (padrão) ou master_admin (acesso pleno à plataforma)
  enum :role, { regular: 0, master_admin: 1 }, default: :regular

  # Vínculo Multi-tenant
  belongs_to :customer
end
