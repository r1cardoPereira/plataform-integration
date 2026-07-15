# app/controllers/api/v1/audit_logs_controller.rb
class Api::V1::AuditLogsController < Api::V1::AdminBaseController

  # GET /api/v1/audit_logs
  def index
    logs = AuditLog
      .where(customer_id: current_customer.id)
      .order(created_at: :desc)
      .limit(200)

    render json: logs.map { |l|
      {
        id:         l.id,
        action:     l.action,
        details:    l.details,
        event_id:   l.event_id,
        created_at: l.created_at
      }
    }
  end
end