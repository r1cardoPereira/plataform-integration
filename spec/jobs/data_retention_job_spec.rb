# spec/jobs/data_retention_job_spec.rb
require "rails_helper"

RSpec.describe DataRetentionJob, type: :job do
  let(:customer) { Customer.create!(name: "Retention Corp", slug: "retention-corp") }
  let(:project)  { Project.create!(name: "Hub Retention", customer: customer) }

  describe "#perform" do
    it "remove eventos antigos em status final com jobs, files e audit_logs preservando recentes e ativos" do
      old_success = Event.create!(
        project: project, external_id: "old_ok", event_type: "order.paid",
        payload: { id: 1 }, status: "SUCCESS", created_at: 45.days.ago
      )
      old_failed = Event.create!(
        project: project, external_id: "old_err", event_type: "order.paid",
        payload: { id: 2 }, status: "FAILED", created_at: 35.days.ago
      )
      old_pending = Event.create!(
        project: project, external_id: "old_pending", event_type: "order.paid",
        payload: { id: 3 }, status: "PENDING", created_at: 60.days.ago
      )
      recent_success = Event.create!(
        project: project, external_id: "new_ok", event_type: "order.paid",
        payload: { id: 4 }, status: "SUCCESS", created_at: 5.days.ago
      )

      [ old_success, old_failed, old_pending, recent_success ].each do |ev|
        ev.jobs.create!(status: "success")
        ev.event_files.create!(storage_key: "key_#{ev.external_id}", file_name: "#{ev.external_id}.json")
        AuditLog.create!(customer: customer, event: ev, action: "event_processed", details: "ok")
      end

      removed = described_class.perform_now(30)

      expect(removed).to eq(2)
      expect(Event.exists?(old_success.id)).to be false
      expect(Event.exists?(old_failed.id)).to be false
      expect(Event.exists?(old_pending.id)).to be true
      expect(Event.exists?(recent_success.id)).to be true
      expect(Job.where(event_id: [ old_success.id, old_failed.id ]).count).to eq(0)
      expect(EventFile.where(event_id: [ old_success.id, old_failed.id ]).count).to eq(0)
      expect(AuditLog.where(event_id: [ old_success.id, old_failed.id ]).count).to eq(0)
      expect(AuditLog.where(event_id: [ old_pending.id, recent_success.id ]).count).to eq(2)
    end

    it "não remove nada quando o período de retenção é <= 0" do
      old_event = Event.create!(
        project: project, external_id: "keep_me", event_type: "order.paid",
        payload: { id: 9 }, status: "SUCCESS", created_at: 90.days.ago
      )

      expect(described_class.perform_now(0)).to eq(0)
      expect(Event.exists?(old_event.id)).to be true
    end
  end
end
