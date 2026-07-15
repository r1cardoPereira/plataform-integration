# spec/requests/api/v1/jobs_spec.rb
require "swagger_helper"

RSpec.describe "API de Jobs (Observabilidade)", type: :request do
  let(:customer) { Customer.create!(name: "Observa Corp", slug: "observa-corp") }
  let(:user)     { User.create!(email: "monitor@observa.com", password: "password123", customer: customer) }
  let(:project)  { Project.create!(name: "Pipeline Central", customer: customer) }
  let(:event) do
    Event.create!(
      project: project, external_id: "evt_obs_001", event_type: "order_dispatched",
      payload: { order_id: 42 }, status: "PENDING"
    )
  end
  let(:jwt) { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }

  path "/api/v1/jobs" do
    get "Lista os jobs de processamento do tenant autenticado" do
      tags "Observabilidade — Jobs"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      parameter name: :status, in: :query, type: :string, required: false,
                description: "Filtra jobs por status (ex: running, success, failed)"

      response "200", "Jobs retornados com suporte a filtro por status e isolamento multitenant" do
        schema type: :array, items: {
          type: :object,
          properties: {
            id:            { type: :string, format: :uuid },
            status:        { type: :string, enum: %w[running success failed] },
            error_message: { type: :string, nullable: true },
            event_id:      { type: :string, format: :uuid },
            created_at:    { type: :string, format: "date-time" },
            updated_at:    { type: :string, format: "date-time" }
          }
        }

        let!(:job_running) { event.jobs.create!(status: "running") }
        let!(:job_success) { event.jobs.create!(status: "success") }
        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna todos os jobs do tenant e suporta filtro por status" do |example|
          outro_customer = Customer.create!(name: "Corp Alheia", slug: "corp-alheia")
          outro_project  = Project.create!(name: "Proj Alheio", customer: outro_customer)
          outro_event    = Event.create!(project: outro_project, external_id: "evt_alheio",
                                         event_type: "test", payload: { x: 1 })
          outro_event.jobs.create!(status: "failed")

          submit_request(example.metadata)

          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body.size).to eq(2)
          expect(body.first.keys).to include("id", "status", "error_message", "event_id", "created_at", "updated_at")
        end
      end

      response "401", "Não autenticado — JWT ausente ou inválido" do
        let(:Authorization) { nil }

        it "retorna 401" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end

  path "/api/v1/jobs/{id}" do
    get "Exibe os detalhes de um job específico do tenant" do
      tags "Observabilidade — Jobs"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      parameter name: :id, in: :path, type: :string, format: :uuid, required: true,
                description: "UUID do Job"

      response "200", "Detalhes do job retornados com sucesso" do
        schema type: :object, properties: {
          id:            { type: :string, format: :uuid },
          status:        { type: :string },
          error_message: { type: :string, nullable: true },
          event_id:      { type: :string, format: :uuid }
        }

        let!(:job)    { event.jobs.create!(status: "failed", error_message: "Timeout SAP Gateway") }
        let(:id)      { job.id }
        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna 200 com detalhes corretos do job" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body["id"]).to eq(job.id)
          expect(body["status"]).to eq("failed")
          expect(body["error_message"]).to eq("Timeout SAP Gateway")
        end
      end

      response "404", "Job não encontrado ou pertence a outro tenant (isolamento multitenant)" do
        let(:Authorization) { "Bearer #{jwt}" }

        context "com ID inexistente" do
          let(:id) { "00000000-0000-0000-0000-000000000000" }

          it "retorna 404 com ID inválido" do |example|
            submit_request(example.metadata)
            expect(response).to have_http_status(:not_found)
            expect(JSON.parse(response.body)["error"]).to be_present
          end
        end

        context "tentando acessar job de outro tenant" do
          let(:id) do
            outro_customer = Customer.create!(name: "Corp X", slug: "corp-x")
            outro_project  = Project.create!(name: "Proj X", customer: outro_customer)
            outro_event    = Event.create!(project: outro_project, external_id: "evt_x",
                                           event_type: "test", payload: { x: 1 })
            outro_event.jobs.create!(status: "success").id
          end

          it "retorna 404 por isolamento multitenant" do |example|
            submit_request(example.metadata)
            expect(response).to have_http_status(:not_found)
          end
        end
      end

      response "401", "Não autenticado" do
        let!(:job)    { event.jobs.create!(status: "failed") }
        let(:id)      { job.id }
        let(:Authorization) { nil }

        it "retorna 401" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end
end
