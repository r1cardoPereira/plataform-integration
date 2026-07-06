class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events, id: :uuid do |t|
      t.uuid :project_id, null: false        # Projeto dono do evento
      t.string :external_id, null: false     # ID único enviado pelo cliente externo [cite: 97]
      t.string :event_type, null: false      # Ex: 'delivery_completed' [cite: 127]
      t.jsonb :payload, null: false, default: {} # Dados puros em JSON [cite: 36]
      t.string :status, null: false, default: 'PENDING' # PENDING, SUCCESS, FAILED [cite: 36, 82, 86]

      t.timestamps
    end

    # Índices cruciais para a esteira de processamento
    add_index :events, :project_id
    add_index :events, :status

    # REGRA DE IDEMPOTÊNCIA: Impede o mesmo external_id dentro de um mesmo projeto
    add_index :events, [ :project_id, :external_id ], unique: true

    # Integridade referencial
    add_foreign_key :events, :projects
  end
end
