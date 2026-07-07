# spec/services/webhook_dispatcher_spec.rb
require 'rails_helper'
require 'net/http'

RSpec.describe WebhookDispatcher, type: :service do
  let(:customer) { Customer.create!(name: 'Empresa Alpha', slug: 'alpha') }
  let(:project) { Project.create!(name: 'Hub de Ingestão', customer: customer) }

  let(:integration) do
    Integration.create!(
      project: project,
      name: 'Endpoint do Cliente',
      system_type: 'webhook',
      encrypted_credentials: { 'url' => 'https://api.testclient.com/v1/receive', 'token' => 'secure_123' }
    )
  end

  let(:mapping) do
    Mapping.create!(
      integration: integration,
      name: 'Envio de Dados Limpos',
      event_type: 'delivery_completed',
      rules: { target_object: 'Order', fields: [] }
    )
  end

  let!(:event) do
    Event.create!(
      project: project,
      external_id: 'evt_web_999',
      event_type: 'delivery_completed',
      payload: { data: 'test' }
    )
  end

  let(:transformed_payload) { { target_object: 'Order', data: { 'Name' => 'JOSE PEREIRA' } } }

  describe '#dispatch!' do
    it 'realiza o disparo HTTP POST com sucesso e atualiza o log do Job' do
      # Simula o comportamento de um servidor externo respondendo 201 Created
      mock_response = Net::HTTPCreated.new('1.1', '201', 'Created')
      allow_any_instance_of(Net::HTTP).to receive(:request).and_return(mock_response)

      dispatcher = WebhookDispatcher.new(mapping.id, transformed_payload, event)
      success = dispatcher.dispatch!

      expect(success).to be true

      # Verifica se o log de auditoria capturou o sucesso do envio
      last_job = event.jobs.last
      expect(last_job.status).to eq('success')
      expect(last_job.error_message).to include('HTTP 201')
    end

    it 'captura falhas de resposta do servidor de destino e salva o erro no banco' do
      # Simula o servidor do cliente fora do ar ou quebrando com HTTP 500
      mock_bad_response = Net::HTTPInternalServerError.new('1.1', '500', 'Internal Server Error')
      allow(mock_bad_response).to receive(:body).and_return('Crash no servidor interno')
      allow_any_instance_of(Net::HTTP).to receive(:request).and_return(mock_bad_response)

      dispatcher = WebhookDispatcher.new(mapping.id, transformed_payload, event)
      success = dispatcher.dispatch!

      expect(success).to be false

      # Verifica se o sistema salvou o stack trace do erro de destino com sucesso
      last_job = event.jobs.last
      expect(last_job.status).to eq('failed')
      expect(last_job.error_message).to include('HTTP 500')
    end
  end
end
