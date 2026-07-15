# spec/services/webhook_adapter_connector_spec.rb
require 'rails_helper'

RSpec.describe WebhookAdapterConnector, type: :service do
  let(:customer)    { Customer.create!(name: 'Webhook Corp', slug: 'webhook-corp') }
  let(:project)     { Project.create!(name: 'Hub Webhook', customer: customer) }
  let(:integration) do
    Integration.create!(
      project:     project,
      name:        'Destino Webhook',
      system_type: 'webhook',
      credentials: { 'url' => 'https://hook.example.com/receiver', 'token' => 'secret_token_xyz' }
    )
  end
  let(:event)   { Event.create!(project: project, external_id: 'evt_wh_001', event_type: 'order_paid', payload: { order_id: 99 }) }
  let(:job_log) { event.jobs.create!(status: 'pending') }
  let(:payload) { { order_id: 99, status: 'paid' } }

  subject(:connector) { described_class.new(integration, payload, job_log) }

  describe '#deliver!' do
    context 'quando o endpoint responde com HTTP 2xx' do
      before do
        stub_request(:post, 'https://hook.example.com/receiver')
          .to_return(status: 200, body: '', headers: {})
      end

      it 'retorna true e marca o job como success' do
        result = connector.deliver!

        expect(result).to be true
        expect(job_log.reload.status).to eq('success')
      end

      it 'envia o payload como JSON no corpo da requisição' do
        connector.deliver!

        expect(WebMock).to have_requested(:post, 'https://hook.example.com/receiver')
          .with(body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      end

      it 'inclui o token Bearer no header Authorization' do
        connector.deliver!

        expect(WebMock).to have_requested(:post, 'https://hook.example.com/receiver')
          .with(headers: { 'Authorization' => 'Bearer secret_token_xyz' })
      end
    end

    context 'quando o endpoint responde com HTTP 4xx/5xx' do
      before do
        stub_request(:post, 'https://hook.example.com/receiver')
          .to_return(status: 503, body: 'Service Unavailable', headers: {})
      end

      it 'retorna false e marca o job como failed' do
        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq('failed')
      end

      it 'registra o código HTTP no error_message do job' do
        connector.deliver!

        expect(job_log.reload.error_message).to include('503')
      end
    end

    context 'quando não há URL configurada nas credenciais (usa fallback)' do
      let(:integration_sem_url) do
        Integration.create!(
          project: project, name: 'Sem URL', system_type: 'webhook',
          credentials: { 'token' => 'tok_fallback' }
        )
      end
      let(:connector_sem_url) { described_class.new(integration_sem_url, payload, job_log) }

      before do
        stub_request(:post, 'https://api.mock-endpoint.com/webhook')
          .to_return(status: 200, body: '', headers: {})
      end

      it 'usa a URL de mock padrão sem falhar' do
        result = connector_sem_url.deliver!

        expect(result).to be true
        expect(WebMock).to have_requested(:post, 'https://api.mock-endpoint.com/webhook')
      end
    end

    context 'quando ocorre timeout de rede' do
      before do
        stub_request(:post, 'https://hook.example.com/receiver')
          .to_timeout
      end

      it 'retorna false e registra o erro de timeout no job' do
        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq('failed')
        expect(job_log.reload.error_message).to include('Falha de Rede/Conector')
      end
    end
  end
end
