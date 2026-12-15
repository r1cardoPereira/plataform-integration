# spec/requests/api/v1/oauth_integrations_spec.rb
require "rails_helper"

RSpec.describe "API de OAuth2 Enterprise Conectores", type: :request do
  let(:customer) { Customer.create!(name: "SF Tenant", slug: "sf-tenant") }
  let(:user)     { User.create!(email: "sf@tenant.com", password: "password123", customer: customer, role: :admin_customer) }
  let(:project)  { Project.create!(name: "CRM Hub", customer: customer) }
  let(:jwt)      { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }
  let(:headers)  { { "Authorization" => "Bearer #{jwt}" } }

  let(:sf_integration) do
    Integration.create!(
      project: project, name: "Salesforce OAuth", system_type: "salesforce",
      auth_type: "oauth2", instance_url: "https://acme.my.salesforce.com",
      oauth_client_id: "cid_sf", oauth_client_secret: "sec_sf",
      credentials: { "auth_strategy" => "oauth_webflow", "instance_url" => "https://acme.my.salesforce.com", "client_id" => "cid_sf", "client_secret" => "sec_sf" }
    )
  end

  let(:sap_integration) do
    Integration.create!(
      project: project, name: "SAP OAuth", system_type: "sap",
      auth_type: "oauth2", instance_url: "https://sap.acme.com",
      oauth_client_id: "cid_sap", oauth_client_secret: "sec_sap",
      credentials: { "connection_type" => "odata", "base_url" => "https://sap.acme.com" }
    )
  end

  let(:signed_state_for) do
    ->(integration) {
      Rails.application.message_verifier(:oauth_integration_state).generate(
        {
          integration_id: integration.id,
          customer_id: integration.project.customer_id,
          provider: integration.system_type
        },
        purpose: :oauth_integration_state,
        expires_in: 15.minutes
      )
    }
  end

  describe "GET /api/v1/integrations/:id/oauth/authorize" do
    it "gera URL de autorização OAuth2 para Salesforce e SAP" do
      get "/api/v1/integrations/#{sf_integration.id}/oauth/authorize", headers: headers
      expect(response).to have_http_status(:ok)
      url = JSON.parse(response.body)["url"]
      expect(url).to include("https://acme.my.salesforce.com/services/oauth2/authorize")
      expect(url).to include("client_id=cid_sf")

      get "/api/v1/integrations/#{sap_integration.id}/oauth/authorize", headers: headers
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["url"]).to include("https://sap.acme.com/oauth/authorize")
    end

    it "retorna 422 para conector sem suporte OAuth2 e 404 para integração de outro tenant" do
      webhook = Integration.create!(
        project: project, name: "WH", system_type: "webhook",
        credentials: { "url" => "https://hook.example.com" }
      )
      get "/api/v1/integrations/#{webhook.id}/oauth/authorize", headers: headers
      expect(response).to have_http_status(:unprocessable_entity)

      outro = Customer.create!(name: "Outro", slug: "outro-oauth")
      outro_proj = Project.create!(name: "Proj Alheio", customer: outro)
      alien_sf = Integration.create!(
        project: outro_proj, name: "Alien SF", system_type: "salesforce",
        credentials: { "auth_strategy" => "oauth_webflow", "instance_url" => "https://alien.my.salesforce.com" }
      )
      get "/api/v1/integrations/#{alien_sf.id}/oauth/authorize", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/v1/integrations/oauth/:provider/callback" do
    it "retorna 400 quando code ou state são inválidos" do
      get "/api/v1/integrations/oauth/salesforce/callback", params: { state: "invalid" }
      expect(response).to have_http_status(:bad_request)
    end

    it "troca o código Salesforce por tokens e redireciona com status oauth_success" do
      state = signed_state_for.call(sf_integration)
      stub_request(:post, "https://acme.my.salesforce.com/services/oauth2/token")
        .to_return(
          status: 200,
          body: { access_token: "tok_ok", refresh_token: "ref_ok", instance_url: "https://acme.my.salesforce.com" }.to_json
        )

      get "/api/v1/integrations/oauth/salesforce/callback", params: { code: "auth_code_1", state: state }

      expect(response).to have_http_status(:found)
      expect(response.headers["Location"]).to include("status=oauth_success&integration_id=#{sf_integration.id}")
      expect(sf_integration.reload.oauth_access_token).to eq("tok_ok")
      expect(sf_integration.oauth_refresh_token).to eq("ref_ok")
    end

    it "rejeita state forjado sem assinatura e state de outro provedor com 400" do
      forged_state = Base64.strict_encode64({ integration_id: sf_integration.id }.to_json)

      get "/api/v1/integrations/oauth/salesforce/callback", params: { code: "auth_code_1", state: forged_state }
      expect(response).to have_http_status(:bad_request)
      expect(sf_integration.reload.oauth_access_token).to be_nil

      sap_state = signed_state_for.call(sap_integration)
      get "/api/v1/integrations/oauth/salesforce/callback", params: { code: "auth_code_1", state: sap_state }
      expect(response).to have_http_status(:bad_request)
    end

    it "bloqueia callback OAuth quando instance_url viola SSRF em produção" do
      sf_integration.update!(instance_url: "http://169.254.169.254")
      state = signed_state_for.call(sf_integration)
      allow(OutboundUrlGuard).to receive(:enforced?).and_return(true)

      get "/api/v1/integrations/oauth/salesforce/callback", params: { code: "auth_code_1", state: state }

      expect(response).to have_http_status(:found)
      expect(response.headers["Location"]).to include("status=oauth_error")
    end

    it "troca código SAP com sucesso e redireciona com oauth_error quando token falha" do
      sap_state = signed_state_for.call(sap_integration)
      stub_request(:post, "https://sap.acme.com/oauth/token")
        .to_return(status: 200, body: { access_token: "sap_tok", refresh_token: "sap_ref", expires_in: 3600 }.to_json)

      get "/api/v1/integrations/oauth/sap/callback", params: { code: "sap_code", state: sap_state }
      expect(response).to have_http_status(:found)
      expect(response.headers["Location"]).to include("status=oauth_success")

      stub_request(:post, "https://sap.acme.com/oauth/token").to_return(status: 400, body: "invalid_code")
      get "/api/v1/integrations/oauth/sap/callback", params: { code: "bad_code", state: sap_state }
      expect(response).to have_http_status(:found)
      expect(response.headers["Location"]).to include("status=oauth_error")
    end
  end
end
