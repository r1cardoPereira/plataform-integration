# spec/requests/api/v1/events_spec.rb
require 'swagger_helper'

RSpec.describe 'Pipeline de Ingestão de Eventos Externos', type: :request do
  path '/api/v1/events' do
    post 'Recebe e enfileira um payload de evento de sistemas parceiros' do
      tags 'Pipeline de Entrada'
      consumes 'application/json'
      produces 'application/json'

      # Indica ao Swagger que este endpoint requer o esquema ProjectApiKey (Header X-API-KEY)
      security [ ProjectApiKey: [] ]

      parameter name: :event_payload, in: :body, schema: {
        type: :object,
        properties: {
          external_id: { type: :string, example: 'evt_982341' },
          event_type: { type: :string, example: 'delivery_completed' },
          payload: { type: :object }
        },
        required: %w[external_id event_type payload]
      }

      # Cenário 1: Autenticação de Sucesso
      response '200', 'Evento validado e enfileirado' do
        schema type: :object, properties: {
          status: { type: :string },
          message: { type: :string }
        }

        let(:customer) { Customer.create!(name: 'Cliente Logística', slug: 'log-cliente') }
        let(:project) { Project.create!(name: 'Produção ERP', customer: customer) }

        # Injeta a API Key gerada automaticamente pelo has_secure_token no cabeçalho do teste
        let(:'X-API-KEY') { project.api_key }
        let(:event_payload) { { external_id: 'evt_1', event_type: 'test', payload: { data: 'ok' } } }

        run_test!
      end

      # Cenário 2: Falha por Chave Inválida
      response '401', 'Não autorizado - X-API-KEY inválida ou ausente' do
        let(:'X-API-KEY') { 'CHAVE_FALSA_9999' }
        let(:event_payload) { { external_id: 'evt_1', event_type: 'test', payload: { data: 'ok' } } }

        run_test!
      end
    end
  end
end
