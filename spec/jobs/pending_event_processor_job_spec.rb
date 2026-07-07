# spec/jobs/pending_event_processor_job_spec.rb
require 'rails_helper'

RSpec.describe PendingEventProcessorJob, type: :job do
  let(:customer) { Customer.create!(name: 'Logística Global', slug: 'log-global') }
  let(:project) { Project.create!(name: 'Ingestor Central', customer: customer) }

  # --- CORREÇÃO: Inserido payload válido para satisfazer a validação do modelo ---
  let!(:pending_event_1) { Event.create!(project: project, external_id: 'evt_p1', event_type: 'test', status: 'PENDING', payload: { status: 'active' }) }
  let!(:pending_event_2) { Event.create!(project: project, external_id: 'evt_p2', event_type: 'test', status: 'PENDING', payload: { status: 'active' }) }

  let!(:success_event)   { Event.create!(project: project, external_id: 'evt_s1', event_type: 'test', status: 'SUCCESS', payload: { status: 'completed' }) }
  # -------------------------------------------------------------------------------

  describe '#perform' do
    it 'encontra apenas os eventos com status PENDING e enfileira um ProcessEventJob para cada um' do
      expect {
        PendingEventProcessorJob.perform_now
      }.to have_enqueued_job(ProcessEventJob).exactly(2).times
    end
  end
end
