class CreateIntegrations < ActiveRecord::Migration[8.1]
  def change
    create_table :integrations, id: :uuid do |t|
      t.uuid :project_id, null: false       # Link explícito com o Projeto associado
      t.string :name, null: false            # Ex: "Salesforce Produção"
      t.string :system_type, null: false     # Ex: "salesforce" ou "sap"

      # Usamos jsonb para guardar chaves, tokens e URLs de forma flexível por conector
      t.jsonb :encrypted_credentials, null: false, default: {}

      t.boolean :active, null: false, default: true

      t.timestamps
    end

    # Índices para performance
    add_index :integrations, :project_id
    add_index :integrations, :system_type

    # Índice especial GIN para buscas rápidas dentro do JSONB no futuro, se necessário
    add_index :integrations, :encrypted_credentials, using: :gin

    # Integridade referencial
    add_foreign_key :integrations, :projects
  end
end
