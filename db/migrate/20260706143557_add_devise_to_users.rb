class AddDeviseToUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users, id: :uuid do |t|
      ## Database authenticatable
      t.string :email,              null: false, default: ""
      t.string :encrypted_password, null: false, default: ""

      ## Recoverable
      t.string   :reset_password_token
      t.datetime :reset_password_sent_at

      ## Rememberable
      t.datetime :remember_created_at

      ## Multi-tenant (Abordagem Explícita):
      # Criamos a coluna diretamente como UUID em vez de usar t.references
      t.uuid :customer_id, null: false

      t.timestamps null: false
    end

    # Índices padrão do Devise
    add_index :users, :email,                unique: true
    add_index :users, :reset_password_token, unique: true

    # Índice manual para a nossa coluna de Tenant (otimiza buscas por empresa)
    add_index :users, :customer_id

    # Amarramos a integridade referencial diretamente no PostgreSQL
    add_foreign_key :users, :customers
  end
end
