class CreateJwtDenylists < ActiveRecord::Migration[8.1]
  def change
    # Criamos a tabela usando UUID como chave primária
    create_table :jwt_denylist, id: :uuid do |t|
      t.string :jti, null: false
      t.datetime :exp, null: false

      t.timestamps
    end

    # Criamos um índice único no campo JTI.
    # Isso é crítico para que a verificação do token de autenticação seja instantânea!
    add_index :jwt_denylist, :jti, unique: true
  end
end
