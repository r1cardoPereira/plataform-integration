class CreateMappings < ActiveRecord::Migration[8.1]
  def change
    create_table :mappings, id: :uuid do |t|
      t.uuid :integration_id, null: false   # Vincula o mapeamento à Integração
      t.string :name, null: false            # Ex: "Mapeamento de Leads"
      t.string :event_type, null: false      # Ex: "delivery_completed"

      # JSON estruturado contendo os campos de origem, destino e funções (UPPERCASE, etc.)
      t.jsonb :rules, null: false, default: {}

      t.timestamps
    end

    # Índices essenciais para o Worker do Sidekiq localizar as regras num estalo de dedos
    add_index :mappings, :integration_id
    add_index :mappings, :event_type
    add_index :mappings, :rules, using: :gin

    # Integridade referencial
    add_foreign_key :mappings, :integrations
  end
end
