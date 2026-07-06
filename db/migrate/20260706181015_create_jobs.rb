class CreateJobs < ActiveRecord::Migration[8.1]
  def change
    create_table :jobs, id: :uuid do |t|
      t.uuid :event_id, null: false         # Evento que este job tentou processar
      t.string :status, null: false, default: 'queued' # queued, running, success, failed
      t.text :error_message                 # Stack trace do erro caso falhe

      t.timestamps
    end

    add_index :jobs, :event_id
    add_foreign_key :jobs, :events
  end
end
