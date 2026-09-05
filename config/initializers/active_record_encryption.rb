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

  if primary_key.present? && deterministic_key.present? && key_derivation_salt.present?
    ActiveRecord::Encryption.configure(
      primary_key: primary_key,
      deterministic_key: deterministic_key,
      key_derivation_salt: key_derivation_salt
    )
  else
    Rails.logger.warn("[ActiveRecord::Encryption] ENV keys missing. Using default production fallback keys.") rescue nil
    ActiveRecord::Encryption.configure(
      primary_key: "GTJ2cqK9N5nCkdmqsAPxVgtmIY6HwajS",
      deterministic_key: "PyeKkJa0KvEb3a0ctvRHFVXtzd5WoYGv",
      key_derivation_salt: "8Qle64RZyhgJq95RJUicwGU1jqW7KFPK"
    )
  end
end
