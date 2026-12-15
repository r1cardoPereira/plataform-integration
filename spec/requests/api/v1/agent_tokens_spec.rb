# spec/requests/api/v1/agent_tokens_spec.rb
require "rails_helper"

RSpec.describe "API /api/v1/agent_tokens", type: :request do
  let(:customer)     { Customer.create!(name: "Acme Tokens", slug: "acme-tokens") }
  let(:other_tenant) { Customer.create!(name: "Beta Corp", slug: "beta-corp") }
  let(:admin_user)   { User.create!(email: "admin@tokens.dev", password: "password123", customer: customer, role: :admin_customer) }
  let(:regular_user) { User.create!(email: "op@tokens.dev", password: "password123", customer: customer, role: :regular) }
  let(:admin_jwt)    { Warden::JWTAuth::UserEncoder.new.call(admin_user, :user, nil).first }
  let(:regular_jwt)  { Warden::JWTAuth::UserEncoder.new.call(regular_user, :user, nil).first }

  describe "POST /api/v1/agent_tokens" do
    it "emite token uma única vez, mascara na listagem e grava AuditLog" do
      post "/api/v1/agent_tokens",
           params:  { agent_token: { name: "Cursor Agent", scopes: %w[events:read events:retry], expires_in_days: 30 } },
           headers: { "Authorization" => "Bearer #{admin_jwt}" },
           as:      :json

      expect(response).to have_http_status(:created)
      created = JSON.parse(response.body)
      expect(created["token"]).to start_with("pi_mcp_")
      expect(created["scopes"]).to eq(%w[events:read events:retry])
      expect(created["active"]).to be true

      get "/api/v1/agent_tokens", headers: { "Authorization" => "Bearer #{admin_jwt}" }
      expect(response).to have_http_status(:ok)
      listed = JSON.parse(response.body)
      expect(listed.length).to eq(1)
      expect(listed.first["token"]).to be_nil
      expect(AuditLog.where(customer: customer, action: "agent_token_created")).to exist
    end

    it "bloqueia criação por operador regular (403)" do
      post "/api/v1/agent_tokens",
           params:  { agent_token: { name: "Tentativa" } },
           headers: { "Authorization" => "Bearer #{regular_jwt}" },
           as:      :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "DELETE /api/v1/agent_tokens/:id" do
    it "revoga token do tenant e bloqueia revogação cross-tenant (404)" do
      own_token, = AgentToken.generate_for!(customer: customer, user: admin_user, name: "Meu Agente")
      foreign_token, = AgentToken.generate_for!(customer: other_tenant, name: "Outro Tenant")

      delete "/api/v1/agent_tokens/#{own_token.id}", headers: { "Authorization" => "Bearer #{admin_jwt}" }
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["active"]).to be false
      expect(AuditLog.where(customer: customer, action: "agent_token_revoked")).to exist

      delete "/api/v1/agent_tokens/#{foreign_token.id}", headers: { "Authorization" => "Bearer #{admin_jwt}" }
      expect(response).to have_http_status(:not_found)
    end
  end
end
