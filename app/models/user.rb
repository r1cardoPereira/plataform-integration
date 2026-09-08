class User < ApplicationRecord
  # Módulos essenciais do Devise + Ativação do JWT e OmniAuth
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :jwt_authenticatable, :omniauthable,
         jwt_revocation_strategy: JwtDenylist,
         omniauth_providers: [ :google_oauth2, :github ]

  # Perfis de acesso: regular (0 - membro), admin_customer (1 - admin do tenant), master_admin (2 - superadmin plataforma)
  enum :role, { regular: 0, admin_customer: 1, master_admin: 2 }, default: :regular

  # Vínculo Multi-tenant — opcional até o onboarding ser concluído
  belongs_to :customer, optional: true

  # Retorna true quando o usuário completou o onboarding (tem um Customer vinculado)
  def onboarding_complete?
    customer_id.present?
  end

  # Localiza usuário existente por provider/uid ou email, ou registra novo usuário social.
  # Novos usuários são criados sem customer — o onboarding posterior vincula o tenant.
  #
  # @param auth [OmniAuth::AuthHash] hash de autenticação retornado pelo provedor OAuth
  # @return [User] usuário encontrado ou criado
  def self.from_omniauth(auth)
    user = find_by(provider: auth.provider, uid: auth.uid) || find_by(email: auth.info.email)

    if user
      user.update(
        provider: auth.provider,
        uid:      auth.uid,
        avatar_url: auth.info.image
      )
      user
    else
      create!(
        email:      auth.info.email,
        password:   Devise.friendly_token[0, 20],
        provider:   auth.provider,
        uid:        auth.uid,
        avatar_url: auth.info.image
      )
    end
  end
end
