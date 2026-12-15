class CreateAgentTokensAndNullableAuditEvent < ActiveRecord::Migration[8.1]
  def change
    create_table :agent_tokens, id: :uuid do |t|
      t.references :customer, type: :uuid, null: false, foreign_key: true
      t.references :user, type: :uuid, null: true, foreign_key: true
      t.string :name, null: false
      t.string :token_prefix, null: false
      t.string :token_digest, null: false
      t.jsonb :scopes, null: false, default: []
      t.datetime :expires_at
      t.datetime :last_used_at
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :agent_tokens, :token_digest, unique: true
    change_column_null :audit_logs, :event_id, true
  end
end
