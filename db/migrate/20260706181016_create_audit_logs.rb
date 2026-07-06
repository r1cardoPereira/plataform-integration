class CreateAuditLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :audit_logs, id: :uuid do |t|
      t.uuid :customer_id, null: false      # Empresa vinculada à ação
      t.uuid :user_id                       # Usuário que fez a ação (null se for do sistema)
      t.string :action, null: false         # Ex: 'mapping.created', 'user.login'
      t.jsonb :details, null: false, default: {} # Metadados adicionais em JSON

      t.timestamps
    end

    add_index :audit_logs, :customer_id
    add_index :audit_logs, :user_id

    add_foreign_key :audit_logs, :customers
    add_foreign_key :audit_logs, :users
  end
end
