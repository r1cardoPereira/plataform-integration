# config/initializers/active_record_encryption.rb
#
# Configura o motor de criptografia nativo do Rails 8 (ActiveRecord::Encryption).
# As chaves são lidas de variáveis de ambiente para suportar CI, Heroku, Render, Fly.io, etc.
# Em desenvolvimento local, fallback para as chaves do config/credentials.yml.enc.
#
# Para gerar novas chaves, execute:
#   bundle exec rails db:encryption:init
#
# Adicione as variáveis ao repositório de secrets do GitHub Actions:
#   AR_ENCRYPTION_PRIMARY_KEY
#   AR_ENCRYPTION_DETERMINISTIC_KEY
#   AR_ENCRYPTION_KEY_DERIVATION_SALT
#
ActiveSupport.on_load(:active_record) do
  primary_key = ENV["AR_ENCRYPTION_PRIMARY_KEY"] ||
                  ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"] ||
                  Rails.application.credentials.dig(:active_record_encryption, :primary_key)

  deterministic_key = ENV["AR_ENCRYPTION_DETERMINISTIC_KEY"] ||
                      ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"] ||
                      Rails.application.credentials.dig(:active_record_encryption, :deterministic_key)

  key_derivation_salt = ENV["AR_ENCRYPTION_KEY_DERIVATION_SALT"] ||
                        ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"] ||
                        Rails.application.credentials.dig(:active_record_encryption, :key_derivation_salt)

  # Em teste/desenvolvimento sem chaves configuradas, usa valores dummy para não quebrar
  if primary_key.present? && deterministic_key.present? && key_derivation_salt.present?
    ActiveRecord::Encryption.configure(
      primary_key: primary_key,
      deterministic_key: deterministic_key,
      key_derivation_salt: key_derivation_salt
    )
  elsif Rails.env.test? || Rails.env.development?
    ActiveRecord::Encryption.configure(
      primary_key: "test-primary-key-32-chars-minimum",
      deterministic_key: "test-deterministic-key-32-chars!",
      key_derivation_salt: "test-key-derivation-salt-32chars"
    )
  else
    raise "ActiveRecord Encryption keys are required in production! " \
          "Set AR_ENCRYPTION_PRIMARY_KEY, AR_ENCRYPTION_DETERMINISTIC_KEY, " \
          "and AR_ENCRYPTION_KEY_DERIVATION_SALT environment variables."
  end
end
