# spec/requests/api/v1/audit_logs_spec.rb
require "swagger_helper"

RSpec.describe "API de Audit Logs (Observabilidade)", type: :request do
  let(:customer) { Customer.create!(name: "AuditCorp", slug: "auditcorp") }
  let(:user)     { User.create!(email: "audit@corp.com", password: "password123", customer: customer) }
  let(:project)  { Project.create!(name: "Rastreador", customer: customer) }
  let(:event) do
    Event.create!(
      project: project, external_id: "evt_audit_001", event_type: "order_shipped",
      payload: { order_id: 7 }, status: "SUCCESS"
    )
  end
  let(:jwt) { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }

  path "/api/v1/audit_logs" do
    get "Lista os audit logs de eventos do tenant autenticado" do
      tags "Observabilidade — Audit Logs"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      response "200", "Audit logs retornados com isolamento multitenant" do
        schema type: :array, items: {
          type: :object,
          properties: {
            id:         { type: :string, format: :uuid },
            action:     { type: :string, example: "event_processed" },
            details:    { type: :string },
            event_id:   { type: :string, format: :uuid },
            created_at: { type: :string, format: "date-time" }
          }
        }

        before do
          AuditLog.create!(customer: customer, event: event,
                           action: "event_processed", details: "Pipeline concluído com sucesso.")
          AuditLog.create!(customer: customer, event: event,
                           action: "event_processed", details: "Falha de conectividade SAP.")
        end

        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna logs do tenant com campos corretos e sem logs de outros tenants" do |example|
          outro = Customer.create!(name: "Espião Corp", slug: "espiao-corp")
          outro_proj = Project.create!(name: "Proj Alheio", customer: outro)
          outro_evt  = Event.create!(project: outro_proj, external_id: "evt_spy",
                                     event_type: "test", payload: { x: 1 })
          AuditLog.create!(customer: outro, event: outro_evt,
                           action: "event_processed", details: "Log Alheio.")

          submit_request(example.metadata)

          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body.size).to eq(2)
          expect(body.first.keys).to include("id", "action", "details", "event_id", "created_at")
          expect(body.map { |l| l["details"] }).not_to include("Log Alheio.")
        end
      end

      response "401", "Não autenticado — JWT ausente ou inválido" do
        let(:Authorization) { nil }

        it "retorna 401 Unauthorized" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end
end
