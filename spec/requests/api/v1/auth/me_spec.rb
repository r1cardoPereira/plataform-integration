# spec/requests/api/v1/auth/me_spec.rb
require "rails_helper"

RSpec.describe "Api::V1::Auth::Me", type: :request do
  let(:customer) { Customer.create!(name: "Empresa Teste", slug: "empresa-teste") }
  let(:user)     { User.create!(email: "admin@empresa.com", password: "password123", customer: customer, role: :admin_customer) }
  let(:token)    { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }
  let(:headers)  { { "Authorization" => "Bearer #{token}" } }

  describe "GET /api/v1/auth/me" do
    context "quando o usuário envia um token JWT válido" do
      it "retorna as informações do perfil com status 200 OK" do
        get "/api/v1/auth/me", headers: headers

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json["user"]["email"]).to eq("admin@empresa.com")
        expect(json["user"]["role"]).to eq("admin_customer")
        expect(json["user"]["onboarding_required"]).to eq(false)
      end
    end

    context "quando o usuário não possui token JWT" do
      it "retorna erro de não autorizado 401 Unauthorized" do
        get "/api/v1/auth/me"

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
