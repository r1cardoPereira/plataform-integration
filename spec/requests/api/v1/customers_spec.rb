# spec/requests/api/v1/customers_spec.rb
require "swagger_helper"

RSpec.describe "API de Customers (Master Admin)", type: :request do
  let!(:master_customer) { Customer.create!(name: "Master Org", slug: "master-org") }
  let!(:master_user) do
    User.create!(
      email: "master@platform.com", password: "password123",
      customer: master_customer, role: :master_admin
    )
  end

  let!(:regular_customer) { Customer.create!(name: "Cliente Regular", slug: "cliente-regular") }
  let!(:regular_user) do
    User.create!(email: "user@regular.com", password: "password123", customer: regular_customer)
  end

  let(:master_jwt)    { Warden::JWTAuth::UserEncoder.new.call(master_user, :user, nil).first }
  let(:regular_jwt)   { Warden::JWTAuth::UserEncoder.new.call(regular_user, :user, nil).first }

  path "/api/v1/customers" do
    get "Lista todos os clientes da plataforma (apenas Master Admin)" do
      tags "Master Admin — Gestão de Clientes"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      response "200", "Lista de customers retornada com sucesso" do
        schema type: :array, items: {
          type: :object,
          properties: {
            id:         { type: :string, format: :uuid },
            name:       { type: :string },
            slug:       { type: :string },
            status:     { type: :string },
            created_at: { type: :string, format: "date-time" }
          }
        }

        let(:Authorization) { "Bearer #{master_jwt}" }

        it "retorna 200 com todos os customers da plataforma" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body.size).to be >= 2
          expect(body.first.keys).to include("id", "name", "slug", "status", "created_at")
        end
      end

      response "403", "Acesso negado — usuário não é Master Admin" do
        let(:Authorization) { "Bearer #{regular_jwt}" }

        it "retorna 403 Forbidden para usuário regular" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:forbidden)
        end
      end

      response "401", "Não autenticado — token JWT ausente ou inválido" do
        let(:Authorization) { nil }

        it "retorna 401 sem autenticação" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end

    post "Cria um novo cliente na plataforma (apenas Master Admin)" do
      tags "Master Admin — Gestão de Clientes"
      security [ UserJwtAuth: [] ]
      consumes "application/json"
      produces "application/json"

      parameter name: :customer_params, in: :body, schema: {
        type: :object,
        properties: {
          customer: {
            type: :object,
            properties: {
              name: { type: :string, example: "Nova Empresa SA" },
              slug: { type: :string, example: "nova-empresa-sa", description: "Opcional — gerado automaticamente a partir do name se omitido" }
            },
            required: %w[name]
          }
        }
      }

      response "201", "Customer criado com sucesso" do
        schema type: :object, properties: {
          id:   { type: :string, format: :uuid },
          name: { type: :string },
          slug: { type: :string }
        }

        let(:Authorization) { "Bearer #{master_jwt}" }
        let(:customer_params) { { customer: { name: "Nova Empresa SA", slug: "nova-empresa-sa" } } }

        it "cria o customer e retorna 201 Created" do |example|
          expect { submit_request(example.metadata) }.to change(Customer, :count).by(1)
          expect(response).to have_http_status(:created)
          body = JSON.parse(response.body)
          expect(body["name"]).to eq("Nova Empresa SA")
          expect(body["slug"]).to eq("nova-empresa-sa")
        end
      end

      response "201", "Slug auto-gerado quando omitido no payload" do
        let(:Authorization) { "Bearer #{master_jwt}" }
        let(:customer_params) { { customer: { name: "Auto Slug Corp" } } }

        it "gera o slug automaticamente a partir do name" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:created)
          expect(JSON.parse(response.body)["slug"]).to eq("auto-slug-corp")
        end
      end

      response "403", "Acesso negado — somente Master Admin pode criar customers" do
        let(:Authorization) { "Bearer #{regular_jwt}" }
        let(:customer_params) { { customer: { name: "Tentativa", slug: "tentativa" } } }

        it "retorna 403 sem criar o registro" do |example|
          expect { submit_request(example.metadata) }.not_to change(Customer, :count)
          expect(response).to have_http_status(:forbidden)
        end
      end

      response "422", "Slug duplicado — violação de unicidade" do
        let(:Authorization) { "Bearer #{master_jwt}" }
        let(:customer_params) { { customer: { name: "Duplicado", slug: "master-org" } } }

        it "retorna 422 com mensagem de validação" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unprocessable_entity)
          expect(JSON.parse(response.body)["messages"]).to be_present
        end
      end
    end
  end
end
