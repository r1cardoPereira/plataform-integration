# spec/integration/load_spec.rb
require 'rails_helper'

RSpec.describe 'Teste de Integração de Carga e Concorrência', type: :integration do
  # Desabilita fixtures transacionais para que as threads paralelas enxerguem os dados no banco
  self.use_transactional_tests = false

  let(:customer) { Customer.create!(name: 'Load Test Corp', slug: 'load-test-corp') }
  let(:project)  { Project.create!(name: 'Projeto Carga', customer: customer) }
  let(:integration) do
    Integration.create!(
      project: project,
      name: 'Destino Carga Webhook',
      system_type: 'webhook',
      credentials: { 'url' => 'https://mock-endpoint.com/load', 'token' => 'secure_load_123' }
    )
  end
  let!(:mapping) do
    Mapping.create!(
      integration: integration,
      name: 'Mapeamento Carga',
      event_type: 'order_created',
      rules: {
        target_object: 'Order',
        fields: [
          { 'source' => 'id', 'target' => 'OrderId', 'transform' => 'UPPERCASE' }
        ]
      }
    )
  end

  before do
    stub_request(:post, 'https://mock-endpoint.com/load')
      .to_return(status: 200, body: '{"status":"ok"}')
  end

  after(:each) do
    # Limpeza manual dos dados pós-teste já que não estamos usando transações
    AuditLog.delete_all
    Job.delete_all
    Event.delete_all
    Mapping.delete_all
    Integration.delete_all
    Project.delete_all
    Customer.delete_all
  end

  describe 'Concorrência com o mesmo evento (Race Condition)' do
    it 'garante que apenas uma thread processe o evento e as demais abortem' do
      event = Event.create!(
        project: project,
        external_id: 'evt_race_100',
        event_type: 'order_created',
        payload: { id: 'ord_999' }
      )

      threads = []
      success_count = 0
      failure_count = 0
      mutex = Mutex.new

      # Dispara 20 threads simultâneas para processar o mesmo evento
      20.times do
        threads << Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            ProcessEventJob.perform_now(event.id)
            mutex.synchronize { success_count += 1 }
          rescue StandardError
            mutex.synchronize { failure_count += 1 }
          end
        end
      end

      threads.each(&:join)

      # Verifica se o evento foi finalizado com sucesso
      expect(event.reload.status).to eq('SUCCESS')

      # Verifica se apenas 1 AuditLog de processamento foi criado para este evento
      expect(AuditLog.where(event_id: event.id).count).to eq(1)

      # Apenas 1 job real deve ter status 'success'
      expect(event.jobs.where(status: 'success').count).to eq(1)
    end
  end

  describe 'Carga com múltiplos eventos concorrentes' do
    it 'processa 50 eventos concorrentes com sucesso sem travar o banco de dados' do
      events = []
      50.times do |i|
        events << Event.create!(
          project: project,
          external_id: "evt_load_#{i}",
          event_type: 'order_created',
          payload: { id: "ord_#{i}" }
        )
      end

      # Dispara processamento simultâneo em lotes de 10 eventos concorrentes
      events.each_slice(10) do |slice|
        threads = slice.map do |event|
          Thread.new do
            ActiveRecord::Base.connection_pool.with_connection do
              ProcessEventJob.perform_now(event.id)
            end
          end
        end
        threads.each(&:join)
      end

      # Verifica se todos os 50 eventos foram processados com sucesso
      expect(Event.where(status: 'SUCCESS').count).to eq(50)
      expect(AuditLog.where(action: 'event_processed').count).to eq(50)
    end
  end
end
