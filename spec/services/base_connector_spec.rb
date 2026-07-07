# spec/services/base_connector_spec.rb
require 'rails_helper'

# 1. Dublê de teste: Simula um conector mal feito que esqueceu de implementar o método core
class BrokenConnector < BaseConnector; end

# 2. Dublê de teste: Simula um conector saudável e bem estruturado
class ValidConnector < BaseConnector
  def execute_delivery
    "HTTP 201: Objeto criado no destino."
  end
end

RSpec.describe BaseConnector, type: :service do
  let(:customer)    { Customer.create!(name: 'Holding Global', slug: 'holding') }
  let(:project)     { Project.create!(name: 'Fábrica de Hubs', customer: customer) }

  # --- CORREÇÃO: Credenciais preenchidas para passar na validação do modelo ---
  let(:integration) do
    Integration.create!(
      project: project,
      name: 'Destino Genérico',
      system_type: 'webhook',
      encrypted_credentials: { 'url' => 'https://api.fake-endpoint.com/v1', 'token' => 'dummy_token' }
    )
  end

  let(:event)       { Event.create!(project: project, external_id: 'evt_conn_01', event_type: 'test', payload: { data: 1 }) }
  let(:job_log)     { event.jobs.create!(status: 'pending') }
  let(:payload)     { { clean_data: 'secured' } }

  describe '#deliver!' do
    it 'estoura uma NotImplementedError se a subclasse não codificar o método execute_delivery' do
      connector = BrokenConnector.new(integration, payload, job_log)

      expect { connector.deliver! }.to raise_error(NotImplementedError)
      expect(job_log.reload.status).to eq('failed')
      expect(job_log.error_message).to include('deve implementar o método protegido')
    end

    it 'processa com sucesso e atualiza o estado do Job se a subclasse cumprir o contrato' do
      connector = ValidConnector.new(integration, payload, job_log)
      result = connector.deliver!

      expect(result).to be true
      expect(job_log.reload.status).to eq('success')
      expect(job_log.error_message).to eq('HTTP 201: Objeto criado no destino.')
    end

    it 'captura falhas genéricas em tempo de execução e salva o rastro sem quebrar o worker' do
      connector = ValidConnector.new(integration, payload, job_log)
      # Força o método saudável a explodir uma queda de conexão simulada
      allow(connector).to receive(:execute_delivery).and_raise(Timeout::Error.new("Timeout de 5s estourado"))

      result = connector.deliver!

      expect(result).to be false
      expect(job_log.reload.status).to eq('failed')
      expect(job_log.error_message).to include('Falha de Rede/Conector: Timeout de 5s estourado')
    end
  end
end
