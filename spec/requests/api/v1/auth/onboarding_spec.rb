# spec/requests/api/v1/auth/onboarding_spec.rb
require "rails_helper"

RSpec.describe "Api::V1::Auth::Onboarding", type: :request do
  describe "POST /api/v1/auth/onboarding" do
    let(:user) do
      User.create!(
        email:    "onboarding_user@example.com",
        password: "password123"
      )
    end

    let(:token) { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }
    let(:headers) { { "Authorization" => "Bearer #{token}" } }

    context "quando o token é válido e os parâmetros estão corretos" do
      it "conclui o onboarding, cria o Customer e promove o usuário a admin_customer" do
        post "/api/v1/auth/onboarding",
             params: { onboarding: { organization_name: "Empresa Teste API" } },
             headers: headers

        expect(response).to have_http_status(:created)
        json = JSON.parse(response.body)

        expect(json["message"]).to eq("Onboarding concluído com sucesso.")
        expect(json["customer"]["name"]).to eq("Empresa Teste API")
        expect(json["customer"]["slug"]).to eq("empresa-teste-api")
        expect(json["user"]["role"]).to eq("admin_customer")

        expect(user.reload.onboarding_complete?).to be true
        expect(user.admin_customer?).to be true
      end
    end

    context "quando o token de autorização está ausente" do
      it "retorna 401 Unauthorized" do
        post "/api/v1/auth/onboarding",
             params: { onboarding: { organization_name: "Empresa Teste API" } }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "quando o nome da organização está em branco" do
      it "retorna 422 Unprocessable Entity" do
        post "/api/v1/auth/onboarding",
             params: { onboarding: { organization_name: "" } },
             headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        json = JSON.parse(response.body)
        expect(json["error"]).to eq("Falha no onboarding.")
      end
    end

    context "quando o usuário já concluiu o onboarding anteriormente" do
      before do
        customer = Customer.create!(name: "Empresa Existente", slug: "empresa-existente")
        user.update!(customer: customer, role: :master_admin)
      end

      it "retorna 422 Unprocessable Entity" do
        post "/api/v1/auth/onboarding",
             params: { onboarding: { organization_name: "Outra Empresa" } },
             headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        json = JSON.parse(response.body)
        expect(json["messages"]).to include("Onboarding já foi concluído para este usuário.")
      end
    end
  end
end
