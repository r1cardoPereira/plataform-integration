# spec/requests/api/v1/connectors_spec.rb
require "swagger_helper"

RSpec.describe "API de Catálogo de Conectores (Portal Admin)", type: :request do
  let(:customer) { Customer.create!(name: "Catalog Corp", slug: "catalog-corp") }
  let(:user)     { User.create!(email: "dev@catalog.com", password: "password123", customer: customer) }
  let(:jwt)      { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }

  path "/api/v1/connectors" do
    get "Lista os conectores registrados e seus schemas de credenciais" do
      tags "Painel Admin — Conectores"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      response "200", "Catálogo de conectores retornado" do
        schema type: :array, items: {
          type: :object,
          properties: {
            key: { type: :string },
            label: { type: :string },
            description: { type: :string },
            category: { type: :string },
            auth_types: { type: :array, items: { type: :string } },
            credential_fields: { type: :array, items: { type: :object } }
          }
        }

        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna todos os conectores com campos declarativos" do |example|
          submit_request(example.metadata)

          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          keys = body.map { |item| item["key"] }
          expect(keys).to include("webhook", "supabase", "slack", "salesforce", "sap")
        end
      end

      response "401", "Não autenticado" do
        let(:Authorization) { nil }

        it "retorna 401" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end
end
