class User < ApplicationRecord
  # Módulos essenciais do Devise + Ativação do JWT
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :jwt_authenticatable, jwt_revocation_strategy: JwtDenylist

  # Vínculo Multi-tenant
  belongs_to :customer
end
