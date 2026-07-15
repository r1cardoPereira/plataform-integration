# spec/requests/api/v1/users_spec.rb
require "swagger_helper"

RSpec.describe "API de Provisionamento de Usuários (Master Admin)", type: :request do
  let!(:master_customer) { Customer.create!(name: "Hub Platform", slug: "hub-platform") }
  let!(:master_user) do
    User.create!(
      email: "master@hub.com", password: "password123",
      customer: master_customer, role: :master_admin
    )
  end
  let!(:target_customer) { Customer.create!(name: "XPTO Logistics", slug: "xpto-logistics") }

  let!(:regular_user) do
    User.create!(email: "regular@hub.com", password: "password123", customer: master_customer)
  end

  let(:master_jwt)   { Warden::JWTAuth::UserEncoder.new.call(master_user, :user, nil).first }
  let(:regular_jwt)  { Warden::JWTAuth::UserEncoder.new.call(regular_user, :user, nil).first }

  path "/api/v1/users" do
    post "Cria e vincula um novo usuário a um tenant (apenas Master Admin)" do
      tags "Master Admin — Gestão de Usuários"
      security [ UserJwtAuth: [] ]
      consumes "application/json"
      produces "application/json"

      parameter name: :user_params, in: :body, schema: {
        type: :object,
        properties: {
          user: {
            type: :object,
            properties: {
              email:       { type: :string, example: "carlos@xpto.com" },
              password:    { type: :string, example: "password123" },
              customer_id: { type: :string, format: :uuid, description: "UUID do tenant ao qual o usuário será vinculado" }
            },
            required: %w[email password customer_id]
          }
        }
      }

      response "201", "Usuário provisionado e vinculado ao tenant com sucesso" do
        schema type: :object, properties: {
          id:          { type: :string, format: :uuid },
          email:       { type: :string },
          role:        { type: :string, enum: %w[regular master_admin] },
          customer_id: { type: :string, format: :uuid }
        }

        let(:Authorization) { "Bearer #{master_jwt}" }
        let(:user_params) do
          { user: { email: "novo@xpto.com", password: "password123", customer_id: target_customer.id } }
        end

        it "cria o usuário com role :regular vinculado ao tenant informado" do |example|
          expect { submit_request(example.metadata) }.to change(User, :count).by(1)

          expect(response).to have_http_status(:created)
          body = JSON.parse(response.body)
          expect(body["email"]).to eq("novo@xpto.com")
          expect(body["role"]).to eq("regular")
          expect(body["customer_id"]).to eq(target_customer.id)
        end
      end

      response "422", "customer_id não encontrado na plataforma" do
        let(:Authorization) { "Bearer #{master_jwt}" }
        let(:user_params) do
          { user: { email: "ghost@x.com", password: "password123",
                    customer_id: "00000000-0000-0000-0000-000000000000" } }
        end

        it "retorna 422 com mensagem de tenant não encontrado" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unprocessable_entity)
          body = JSON.parse(response.body)
          expect(body["messages"]).to include("Tenant não encontrado com o ID informado.")
        end
      end

      response "422", "E-mail já cadastrado na plataforma" do
        let(:Authorization) { "Bearer #{master_jwt}" }
        let(:user_params) do
          { user: { email: "master@hub.com", password: "password123", customer_id: target_customer.id } }
        end

        it "retorna 422 indicando e-mail duplicado" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unprocessable_entity)
          body = JSON.parse(response.body)
          expect(body["messages"]).to be_present
        end
      end

      response "403", "Acesso negado — somente Master Admin pode provisionar usuários" do
        let(:Authorization) { "Bearer #{regular_jwt}" }
        let(:user_params) do
          { user: { email: "tentativa@corp.com", password: "password123", customer_id: target_customer.id } }
        end

        it "retorna 403 sem criar usuário" do |example|
          expect { submit_request(example.metadata) }.not_to change(User, :count)
          expect(response).to have_http_status(:forbidden)
        end
      end

      response "401", "Não autenticado — JWT ausente" do
        let(:Authorization) { nil }
        let(:user_params) do
          { user: { email: "anonimo@corp.com", password: "password123", customer_id: target_customer.id } }
        end

        it "retorna 401 sem criar usuário" do |example|
          expect { submit_request(example.metadata) }.not_to change(User, :count)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end
end
