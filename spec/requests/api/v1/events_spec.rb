# spec/requests/api/v1/events_spec.rb
require 'swagger_helper'

RSpec.describe 'Pipeline de Ingestão de Eventos Externos', type: :request do
  path '/api/v1/events' do
    post 'Recebe e enfileira um payload de evento de sistemas parceiros' do
      tags 'Pipeline de Entrada'
      consumes 'application/json'
      produces 'application/json'

      # Exige o cabeçalho X-API-KEY configurado no swagger_helper
      security [ ProjectApiKey: [] ]

      # Define o parâmetro esperado encapsulado em :event para bater com o strong params do Rails
      parameter name: :event_payload, in: :body, schema: {
        type: :object,
        properties: {
          event: {
            type: :object,
            properties: {
              external_id: { type: :string, example: 'evt_982341' },
              event_type: { type: :string, example: 'delivery_completed' },
              payload: { type: :object }
            },
            required: %w[external_id event_type payload]
          }
        },
        required: %w[event]
      }

      # ========================================================================
      # CENÁRIO 1: Sucesso com Enfileiramento Assíncrono (HTTP 202)
      # ========================================================================
      # spec/requests/api/v1/events_spec.rb

      response '202', 'Evento validado e enfileirado com sucesso' do
        schema type: :object, properties: {
          status: { type: :string, example: 'PENDING' },
          message: { type: :string }
        }

        let(:customer) { Customer.create!(name: 'Cliente Logística', slug: 'log-cliente') }
        let(:project) { Project.create!(name: 'Produção ERP', customer: customer) }
        let(:'X-API-KEY') { project.api_key }
        let(:event_payload) { { event: { external_id: 'evt_uniq_123', event_type: 'delivery_completed', payload: { order_id: 1 } } } }

        # --- CORREÇÃO CIRÚRGICA DA TAREFA PIPE-004 ---
        # Passamos |example| para dar ao Rswag o escopo correto de metadados
        it 'salva no banco como PENDING e joga o ProcessEventJob para segundo plano' do |example|
          expect {
            submit_request(example.metadata)
          }.to have_enqueued_job(ProcessEventJob)

          expect(response.status).to eq(202)
          expect(JSON.parse(response.body)['status']).to eq('PENDING')
        end
        # ------------------------------------
      end

      # ========================================================================
      # CENÁRIO 2: Idempotência Ativa - Bloqueio de Registro Duplicado (HTTP 409)
      # ========================================================================
      response '409', 'Conflito - Registro Duplicado (Idempotência)' do
        schema type: :object, properties: {
          status: { type: :string, example: 'DUPLICATE' },
          message: { type: :string }
        }

        let(:customer) { Customer.create!(name: 'Cliente Logística', slug: 'log-cliente') }
        let(:project) { Project.create!(name: 'Produção ERP', customer: customer) }
        let(:'X-API-KEY') { project.api_key }
        let(:event_payload) { { event: { external_id: 'evt_dup_999', event_type: 'delivery_completed', payload: { order_id: 1 } } } }

        before do
          # Força a criação de um registro idêntico antes do teste rodar para disparar o RecordNotUnique
          Event.create!(project: project, external_id: 'evt_dup_999', event_type: 'delivery_completed', payload: { order_id: 1 })
        end

        run_test!
      end

      # ========================================================================
      # CENÁRIO 3: Falha de Autenticação por Chave Inválida (HTTP 401)
      # ========================================================================
      response '401', 'Não autorizado - X-API-KEY inválida ou ausente' do
        let(:'X-API-KEY') { 'CHAVE_FALSA_9999' }
        let(:event_payload) { { event: { external_id: 'evt_uniq_456', event_type: 'delivery_completed', payload: { order_id: 1 } } } }

        run_test!
      end
    end
  end
end
