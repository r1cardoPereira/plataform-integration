require 'rails_helper'

RSpec.describe Api::V1::OauthIntegrationsController, type: :controller do
  let(:customer) { Customer.create!(name: "Master Tenant", slug: "master-tenant") }
  let(:user) { User.create!(email: "admin@example.com", password: "password123", customer: customer, role: :master_admin) }
  let(:project) { Project.create!(name: "Default Project", customer: customer, api_key: "p_12345678") }
  
  let!(:integration) do
    Integration.create!(
      name: "Salesforce CRM",
      system_type: "salesforce",
      auth_type: "oauth2",
      project: project,
      credentials_ciphertext: { "api_key" => "dummy" }.to_json,
      oauth_client_id: "client_123",
      oauth_client_secret: "secret_123",
      instance_url: "https://test.salesforce.com"
    )
  end

  before do
    token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first
    request.headers['Authorization'] = "Bearer #{token}"
  end

  describe "GET #authorize_url" do
    it "retorna a URL de autorização OAuth do Salesforce com o id da integração" do
      get :authorize_url, params: { id: integration.id }
      expect(response).to have_http_status(:ok)
      
      json = JSON.parse(response.body)
      expect(json["url"]).to include("https://test.salesforce.com/services/oauth2/authorize")
      expect(json["url"]).to include("client_id=client_123")
    end
  end
end
