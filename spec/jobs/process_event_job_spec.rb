# spec/jobs/process_event_job_spec.rb
require 'rails_helper'

RSpec.describe ProcessEventJob, type: :job do
  let(:customer) { Customer.create!(name: 'Empresa Teste', slug: 'empresa-teste') }
  let(:project) { Project.create!(name: 'Projeto Ingestão', customer: customer) }

  let(:event) do
    Event.create!(
      project: project,
      external_id: 'evt_job_test_123',
      event_type: 'delivery_completed',
      payload: { order_id: 50 }
    )
  end

  describe '#perform' do
    context 'quando não há mapeamentos configurados' do
      it 'finaliza o evento com SUCCESS e cria AuditLog' do
        expect(event.status).to eq('PENDING')

        expect {
          ProcessEventJob.perform_now(event.id)
        }.to change(AuditLog, :count).by(1)

        expect(event.reload.status).to eq('SUCCESS')

        audit = AuditLog.last
        expect(audit.event_id).to eq(event.id)
        expect(audit.customer_id).to eq(customer.id)
        expect(audit.action).to eq('event_processed')
      end
    end

    context 'quando o event_id não existe' do
      it 'retorna sem erro e sem criar AuditLog' do
        expect {
          ProcessEventJob.perform_now('id-inexistente-9999')
        }.not_to change(AuditLog, :count)
      end
    end

    context 'quando o EventLifecycleManager falha catastroficamente' do
      it 'propaga o erro após tentar registrar auditoria' do
        allow(EventLifecycleManager).to receive(:finalize!).and_raise(StandardError, "DB down")

        expect {
          ProcessEventJob.perform_now(event.id)
        }.to raise_error(StandardError, "DB down")
      end
    end

    context 'quando o evento já está sendo processado por outro worker' do
      it 'não processa o evento novamente e encerra silenciosamente' do
        event.update!(status: 'PROCESSING')

        expect(MappingEngine).not_to receive(:new)

        expect {
          ProcessEventJob.perform_now(event.id)
        }.not_to change(AuditLog, :count)

        expect(event.reload.status).to eq('PROCESSING')
      end
    end

    context 'garantia de concorrência' do
      it 'marca status como PROCESSING durante a execução' do
        status_during_run = nil
        allow_any_instance_of(MappingEngine).to receive(:execute!) do
          status_during_run = event.reload.status
          []
        end

        ProcessEventJob.perform_now(event.id)
        expect(status_during_run).to eq('PROCESSING')
        expect(event.reload.status).to eq('SUCCESS')
      end
    end
  end
end
