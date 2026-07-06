class CreateFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :files, id: :uuid do |t|
      t.uuid :event_id, null: false         # Evento ao qual o arquivo está atrelado [cite: 148]
      t.string :storage_key, null: false    # Caminho/Chave do objeto dentro do AWS S3 [cite: 140, 148]
      t.string :file_name, null: false      # Nome original do arquivo (ex: 'assinatura.png')

      t.timestamps
    end

    add_index :files, :event_id
    add_foreign_key :files, :events
  end
end
