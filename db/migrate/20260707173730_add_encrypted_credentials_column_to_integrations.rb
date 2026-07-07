class AddEncryptedCredentialsColumnToIntegrations < ActiveRecord::Migration[8.1]
  def up
    # Adiciona nova coluna de texto para armazenar as credenciais criptografadas
    # O ActiveRecord Encryption usa texto puro (Base64 JSON) como formato de armazenamento
    add_column :integrations, :credentials_ciphertext, :text

    # Remove o índice GIN da coluna antiga (não é suportado em colunas criptografadas)
    remove_index :integrations, :encrypted_credentials,
                 name: "index_integrations_on_encrypted_credentials",
                 if_exists: true

    # Migra os dados existentes da coluna antiga para a nova (sem criptografia de migração,
    # pois os dados de desenvolvimento/teste não contêm credenciais reais)
    Integration.find_each do |integration|
      integration.update_column(:credentials_ciphertext, integration.encrypted_credentials.to_json)
    end

    # Remove a coluna legada após migração dos dados
    remove_column :integrations, :encrypted_credentials
  end

  def down
    add_column :integrations, :encrypted_credentials, :jsonb, default: {}, null: false
    add_index :integrations, :encrypted_credentials,
              name: "index_integrations_on_encrypted_credentials",
              using: :gin

    remove_column :integrations, :credentials_ciphertext
  end
end
