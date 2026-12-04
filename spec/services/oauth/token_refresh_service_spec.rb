# spec/services/oauth/token_refresh_service_spec.rb
require "rails_helper"

RSpec.describe Oauth::TokenRefreshService, type: :service do
  let(:customer) { Customer.create!(name: "OAuth Corp", slug: "oauth-corp") }
  let(:project)  { Project.create!(name: "Hub OAuth", customer: customer) }

  describe "#call" do
    it "retorna true imediatamente quando a integração não usa oauth2" do
      integration = Integration.create!(
        project: project, name: "Webhook Simples", system_type: "webhook",
        auth_type: "api_key", credentials: { "url" => "https://hook.example.com" }
      )

      expect(described_class.new(integration).call).to be true
    end

    it "retorna true sem HTTP quando o token ainda é válido por mais de 5 minutos" do
      integration = Integration.create!(
        project: project, name: "SF Fresh", system_type: "salesforce",
        auth_type: "oauth2", instance_url: "https://acme.my.salesforce.com",
        oauth_access_token: "valid_tok", oauth_expires_at: 30.minutes.from_now,
        credentials: { "auth_strategy" => "oauth_webflow", "instance_url" => "https://acme.my.salesforce.com" }
      )

      expect(described_class.new(integration).call).to be true
    end

    it "renova o token do Salesforce com sucesso e atualiza instância/expiração" do
      integration = Integration.create!(
        project: project, name: "SF Expiring", system_type: "salesforce",
        auth_type: "oauth2", instance_url: "https://login.salesforce.com",
        oauth_client_id: "sf_cid", oauth_client_secret: "sf_sec",
        oauth_refresh_token: "sf_ref", oauth_expires_at: 1.minute.from_now,
        credentials: { "auth_strategy" => "oauth_webflow", "instance_url" => "https://login.salesforce.com" }
      )

      stub_request(:post, "https://login.salesforce.com/services/oauth2/token")
        .to_return(
          status: 200,
          body: { access_token: "new_sf_tok", instance_url: "https://na99.salesforce.com" }.to_json
        )

      expect(described_class.new(integration).call).to be true
      integration.reload
      expect(integration.oauth_access_token).to eq("new_sf_tok")
      expect(integration.instance_url).to eq("https://na99.salesforce.com")
    end

    it "desativa a integração Salesforce quando o endpoint OAuth responde erro" do
      integration = Integration.create!(
        project: project, name: "SF Revoked", system_type: "salesforce", active: true,
        auth_type: "oauth2", instance_url: "https://login.salesforce.com",
        oauth_client_id: "sf_cid", oauth_client_secret: "sf_sec",
        oauth_refresh_token: "bad_ref", oauth_expires_at: 10.minutes.ago,
        credentials: { "auth_strategy" => "oauth_webflow", "instance_url" => "https://login.salesforce.com" }
      )

      stub_request(:post, "https://login.salesforce.com/services/oauth2/token")
        .to_return(status: 400, body: { error: "invalid_grant" }.to_json)

      expect(described_class.new(integration).call).to be false
      expect(integration.reload.active).to be false
    end

    it "renova o token do SAP via Basic Auth com sucesso" do
      integration = Integration.create!(
        project: project, name: "SAP OAuth", system_type: "sap",
        auth_type: "oauth2", instance_url: "https://sap.example.com",
        oauth_client_id: "sap_cid", oauth_client_secret: "sap_sec",
        oauth_refresh_token: "sap_ref", oauth_expires_at: 1.minute.ago,
        credentials: { "connection_type" => "odata", "base_url" => "https://sap.example.com" }
      )

      stub_request(:post, "https://sap.example.com/oauth/token")
        .to_return(status: 200, body: { access_token: "new_sap_tok", expires_in: 7200 }.to_json)

      expect(described_class.new(integration).call).to be true
      expect(integration.reload.oauth_access_token).to eq("new_sap_tok")
    end

    it "desativa a integração e retorna false em erro HTTP SAP ou exceção de rede" do
      integration = Integration.create!(
        project: project, name: "SAP Fail", system_type: "sap", active: true,
        auth_type: "oauth2", instance_url: "https://sap.example.com",
        oauth_client_id: "sap_cid", oauth_client_secret: "sap_sec",
        oauth_refresh_token: "sap_ref", oauth_expires_at: 1.minute.ago,
        credentials: { "connection_type" => "odata", "base_url" => "https://sap.example.com" }
      )

      stub_request(:post, "https://sap.example.com/oauth/token").to_return(status: 401, body: "unauthorized")
      expect(described_class.new(integration).call).to be false
      expect(integration.reload.active).to be false

      integration.update!(active: true)
      stub_request(:post, "https://sap.example.com/oauth/token").to_raise(Timeout::Error.new("timeout"))
      expect(described_class.new(integration).call).to be false
      expect(integration.reload.active).to be false
    end
  end
end
