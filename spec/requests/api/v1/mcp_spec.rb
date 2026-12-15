# spec/requests/api/v1/mcp_spec.rb
require "rails_helper"

RSpec.describe "MCP Streamable HTTP Server (/api/v1/mcp)", type: :request do
  include ActiveJob::TestHelper

  let(:customer)     { Customer.create!(name: "MCP Tenant", slug: "mcp-tenant") }
  let(:other_tenant) { Customer.create!(name: "Other Tenant", slug: "other-mcp-tenant") }
  let(:user)         { User.create!(email: "mcp@acme.dev", password: "password123", customer: customer, role: :admin_customer) }
  let(:project)      { Project.create!(customer: customer, name: "Checkout Hub") }
  let(:other_proj)   { Project.create!(customer: other_tenant, name: "Alien Hub") }

  let!(:webhook_int) do
    Integration.create!(
      project:     project,
      name:        "Orders Webhook",
      system_type: "webhook",
      active:      true,
      credentials: { "url" => "https://hooks.acme.test/orders", "signing_secret" => "super_secret_hmac" }
    )
  end

  let!(:failed_event) do
    Event.create!(
      project:     project,
      external_id: "evt_mcp_fail_1",
      event_type:  "order.paid",
      status:      "FAILED",
      payload:     { data: { id: "ORD-99", status: "paid" } }
    )
  end

  let!(:foreign_event) do
    Event.create!(
      project:     other_proj,
      external_id: "evt_alien_1",
      event_type:  "order.paid",
      status:      "FAILED",
      payload:     { secret: true }
    )
  end

  def post_mcp(token, payload)
    post "/api/v1/mcp",
         params:  payload.to_json,
         headers: { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json" }
  end

  it "rejeita chamadas sem token válido (401)" do
    post "/api/v1/mcp", params: { jsonrpc: "2.0", id: 1, method: "initialize" }.to_json
    expect(response).to have_http_status(:unauthorized)
    expect(JSON.parse(response.body).dig("error", "code")).to eq(-32_001)
  end

  it "executa initialize e filtra tools/list conforme escopos do token" do
    _, read_only_raw = AgentToken.generate_for!(customer: customer, user: user, name: "Reader", scopes: %w[events:read])

    post_mcp(read_only_raw, { jsonrpc: "2.0", id: 1, method: "initialize" })
    expect(response).to have_http_status(:ok)
    init_body = JSON.parse(response.body)
    expect(init_body.dig("result", "serverInfo", "name")).to eq("platform-integration-mcp")

    post_mcp(read_only_raw, { jsonrpc: "2.0", id: 2, method: "tools/list" })
    tool_names = JSON.parse(response.body).dig("result", "tools").map { |t| t["name"] }
    expect(tool_names).to contain_exactly("list_events", "inspect_event")

    post_mcp(read_only_raw, { jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "retry_event", arguments: { event_id: failed_event.id } } })
    expect(JSON.parse(response.body).dig("error", "code")).to eq(-32_003)
  end

  it "executa list_connectors (mascarado), test_connector, list_events, inspect_event e retry_event com AuditLog" do
    _, full_raw = AgentToken.generate_for!(
      customer: customer, user: user, name: "Ops Copilot", scopes: AgentToken::ALLOWED_SCOPES
    )

    post_mcp(full_raw, { jsonrpc: "2.0", id: 10, method: "tools/call", params: { name: "list_connectors", arguments: {} } })
    conn_data = JSON.parse(JSON.parse(response.body).dig("result", "content", 0, "text"))
    expect(conn_data["integrations"].first.dig("credentials", "signing_secret")).to eq("••••••••")

    stub_request(:get, "https://hooks.acme.test/orders").to_return(status: 200, body: "ok")
    post_mcp(full_raw, { jsonrpc: "2.0", id: 11, method: "tools/call", params: { name: "test_connector", arguments: { integration_id: webhook_int.id } } })
    test_data = JSON.parse(JSON.parse(response.body).dig("result", "content", 0, "text"))
    expect(test_data["success"]).to be true
    expect(AuditLog.where(customer: customer, action: "mcp_test_connector")).to exist

    post_mcp(full_raw, { jsonrpc: "2.0", id: 12, method: "tools/call", params: { name: "list_events", arguments: { status: "FAILED" } } })
    events_data = JSON.parse(JSON.parse(response.body).dig("result", "content", 0, "text"))
    ids = events_data["events"].map { |e| e["id"] }
    expect(ids).to include(failed_event.id)
    expect(ids).not_to include(foreign_event.id)

    expect {
      post_mcp(full_raw, { jsonrpc: "2.0", id: 13, method: "tools/call", params: { name: "retry_event", arguments: { event_id: failed_event.id } } })
    }.to have_enqueued_job(ProcessEventJob).with(failed_event.id)

    expect(failed_event.reload.status).to eq("PENDING")
    retry_log = AuditLog.find_by!(customer: customer, action: "mcp_retry_event")
    expect(retry_log.details["agent_token_name"]).to eq("Ops Copilot")
  end

  it "retorna isError true ao tentar retry cross-tenant" do
    _, full_raw = AgentToken.generate_for!(customer: customer, name: "Ops Copilot", scopes: AgentToken::ALLOWED_SCOPES)
    post_mcp(full_raw, { jsonrpc: "2.0", id: 20, method: "tools/call", params: { name: "retry_event", arguments: { event_id: foreign_event.id } } })
    expect(JSON.parse(response.body).dig("result", "isError")).to be true
  end
end
