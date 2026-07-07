class AddEventToAuditLogs < ActiveRecord::Migration[8.1]
  def change
    add_reference :audit_logs, :event, null: false, foreign_key: true, type: :uuid
  end
end
