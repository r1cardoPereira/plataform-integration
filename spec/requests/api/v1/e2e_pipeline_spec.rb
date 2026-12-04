# spec/requests/api/v1/e2e_pipeline_spec.rb
require "rails_helper"
require "openssl"

RSpec.describe "Pipeline E2E HTTP -> Solid Queue -> Conector -> AuditLog", type: :request do
  it "executa o ciclo completo de login, projeto, conector HMAC, mapeamento JSONB, ingestão e auditoria" do
    customer = Customer.create!(name: "E2E Acme", slug: "e2e-acme")
    User.create!(email: "e2e@acme.dev", password: "password123", customer: customer, role: :admin_customer)

    # 1. Login via JWT
    post "/api/v1/auth/login", params: { user: { email: "e2e@acme.dev", password: "password123" } }, as: :json
    expect(response).to have_http_status(:ok)
    token = response.headers["Authorization"]&.sub(/^Bearer\s+/, "") || JSON.parse(response.body)["token"]
    expect(token).to be_present
    auth_headers = { "Authorization" => "Bearer #{token}" }

    # 2. Cria projeto e captura X-API-KEY
    post "/api/v1/projects", params: { project: { name: "E2E Store" } }, headers: auth_headers, as: :json
    expect(response).to have_http_status(:created)
    project_json = JSON.parse(response.body)
    api_key = project_json["api_key"]
    project_id = project_json["id"]

    # 3. Cria conector HTTP Webhook com assinatura HMAC-SHA256
    signing_secret = "e2e_hmac_secret"
    post "/api/v1/integrations", params: {
      integration: {
        project_id: project_id,
        name: "E2E Webhook",
        system_type: "webhook",
        credentials: {
          "url" => "https://receiver.e2e.test/orders",
          "http_method" => "POST",
          "signing_secret" => signing_secret
        }
      }
    }, headers: auth_headers, as: :json
    expect(response).to have_http_status(:created)
    integration_id = JSON.parse(response.body)["id"]

    # 4. Cria regra de mapeamento JSONB
    post "/api/v1/mappings", params: {
      mapping: {
        integration_id: integration_id,
        name: "Order Paid E2E",
        event_type: "order.paid",
        rules: {
          "target_object" => "orders",
          "fields" => [
            { "source" => "data.id", "target" => "external_id" },
            { "source" => "data.status", "target" => "status", "transform" => "UPPERCASE" }
          ]
        }
      }
    }, headers: auth_headers, as: :json
    expect(response).to have_http_status(:created)

    # 5. Ingere evento com X-API-KEY (202 Accepted)
    post "/api/v1/events",
         params: {
           event: {
             external_id: "evt_e2e_100",
             event_type: "order.paid",
             payload: { data: { id: "ORD-100", status: "paid" } }
           }
         },
         headers: { "X-API-KEY" => api_key },
         as: :json
    expect(response).to have_http_status(:accepted)

    event = Event.find_by!(external_id: "evt_e2e_100")

    # 6. Processa o job com WebMock validando payload transformado + HMAC-SHA256
    expected_body = { "external_id" => "ORD-100", "status" => "PAID" }.to_json
    expected_sig = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', signing_secret, expected_body)}"

    stub_request(:post, "https://receiver.e2e.test/orders")
      .with(body: expected_body, headers: { "X-Hub-Signature-256" => expected_sig })
      .to_return(status: 200, body: { ok: true }.to_json)

    ProcessEventJob.perform_now(event.id)

    # 7. Confirma status SUCCESS no detalhe do evento e trilha no AuditLog
    get "/api/v1/events/#{event.id}", headers: auth_headers
    expect(response).to have_http_status(:ok)
    detail = JSON.parse(response.body)
    expect(detail["status"]).to eq("SUCCESS")
    expect(detail["jobs"].first["status"]).to eq("success")

    get "/api/v1/audit_logs", headers: auth_headers
    expect(response).to have_http_status(:ok)
    logs = JSON.parse(response.body)
    expect(logs.any? { |l| l["event_id"] == event.id && l["action"] == "event_processed" }).to be true
  end
end
