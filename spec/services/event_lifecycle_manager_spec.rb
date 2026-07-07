# spec/services/event_lifecycle_manager_spec.rb
require 'rails_helper'

RSpec.describe EventLifecycleManager, type: :service do
  let(:customer) { Customer.create!(name: 'Logística de Portugal', slug: 'log-pt') }
  let(:project)  { Project.create!(name: 'Core Ingestion Pipeline', customer: customer) }

  # O evento inicia no estado padrão: PENDING
  let!(:event)   { Event.create!(project: project, external_id: 'evt_cycle_999', event_type: 'order_dispatched', status: 'PENDING', payload: { 'item' => 'MacBook' }) }

  describe '.finalize!' do
    context 'quando finalizado com SUCESSO' do
      it 'atualiza o status do evento para SUCCESS e grava o rastro no AuditLog' do
        expect {
          described_class.finalize!(
            event,
            'SUCCESS',
            message: 'Injeção confirmada no Salesforce e SAP OData.',
            metadata: { duration_ms: 124 }
          )
        }.to change(AuditLog, :count).by(1)

        expect(event.reload.status).to eq('SUCCESS')

        last_log = AuditLog.last

        # Validações das relações obrigatórias do teu modelo
        expect(last_log.event_id).to eq(event.id)
        expect(last_log.customer_id).to eq(customer.id)
        expect(last_log.details).to eq('Injeção confirmada no Salesforce e SAP OData.')

        # Validações condicionais de colunas opcionais
        columns = AuditLog.column_names
        if columns.include?('status')
          expect(last_log.status).to eq('success')
        end

        if columns.include?('metadata')
          expect(last_log.metadata['duration_ms']).to eq(124)
          expect(last_log.metadata).to have_key('processed_at')
        end
      end
    end

    context 'quando finalizado com FALHA' do
      it 'marca o evento como FAILED e regista o motivo da quebra da esteira' do
        expect {
          described_class.finalize!(
            event,
            'FAILED',
            message: 'Erro crítico: SAP Gateway retornou HTTP 503 Service Unavailable.'
          )
        }.to change(AuditLog, :count).by(1)

        expect(event.reload.status).to eq('FAILED')

        last_log = AuditLog.last
        expect(last_log.event_id).to eq(event.id)
        expect(last_log.customer_id).to eq(customer.id)
        expect(last_log.details).to include('HTTP 503')
      end
    end

    context 'Blindagem de Parâmetros e Atomicidade' do
      it 'estoura uma ArgumentError se passarem um status bizarro' do
        expect {
          described_class.finalize!(event, 'INVALID_STATUS')
        }.to raise_error(ArgumentError)

        expect(event.reload.status).to eq('PENDING')
      end

      it 'executa Rollback completo se a escrita do AuditLog falhar' do
        allow(AuditLog).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(AuditLog.new))

        expect {
          begin
            described_class.finalize!(event, 'SUCCESS')
          rescue ActiveRecord::RecordInvalid
            nil
          end
        }.not_to change { event.reload.status }

        expect(event.reload.status).to eq('PENDING')
      end
    end
  end
end
