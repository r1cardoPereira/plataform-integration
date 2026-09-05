require 'rails_helper'

RSpec.describe Oauth::TokenRefreshService, type: :service do
  let(:customer) { Customer.create!(name: "Master Tenant", slug: "master-tenant") }
  let(:project) { Project.create!(name: "Default Project", customer: customer, api_key: "p_12345678") }
  
  let(:integration) do
    Integration.create!(
      name: "Salesforce CRM",
      system_type: "salesforce",
      auth_type: "oauth2",
      project: project,
      credentials_ciphertext: { "api_key" => "dummy" }.to_json,
      oauth_client_id: "client_123",
      oauth_client_secret: "secret_123",
      oauth_refresh_token: "refresh_123",
      oauth_expires_at: 10.minutes.ago,
      instance_url: "https://test.salesforce.com"
    )
  end

  subject { described_class.new(integration) }

  describe "#call" do
    context "quando a integração não é OAuth2" do
      before { integration.update!(auth_type: "api_key") }

      it "retorna true sem fazer requisição externa" do
        expect(subject.call).to be true
      end
    end

    context "quando o token ainda está válido" do
      before { integration.update!(oauth_expires_at: 1.hour.from_now) }

      it "retorna true sem renovar" do
        expect(subject.call).to be true
      end
    end

    context "quando o token Salesforce está expirado" do
      before do
        stub_request(:post, "https://test.salesforce.com/services/oauth2/token")
          .to_return(
            status: 200,
            body: { access_token: "new_access_token", instance_url: "https://test.salesforce.com" }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it "renova o token de acesso com sucesso" do
        expect(subject.call).to be true
        expect(integration.reload.oauth_access_token).to eq("new_access_token")
      end
    end
  end
end
