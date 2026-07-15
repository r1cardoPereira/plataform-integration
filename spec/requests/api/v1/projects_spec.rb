# spec/requests/api/v1/projects_spec.rb
require "swagger_helper"

RSpec.describe "API de Projetos (Portal Admin)", type: :request do
  let(:customer) { Customer.create!(name: "Empresa Alfa", slug: "empresa-alfa") }
  let(:user)     { User.create!(email: "admin@alfa.com", password: "password123", customer: customer) }
  let(:jwt)      { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }

  path "/api/v1/projects" do
    get "Lista os projetos do tenant autenticado" do
      tags "Painel Admin — Projetos"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      response "200", "Lista de projetos do tenant retornada com sucesso" do
        schema type: :array, items: {
          type: :object,
          properties: {
            id:         { type: :string, format: :uuid },
            name:       { type: :string },
            api_key:    { type: :string },
            created_at: { type: :string, format: "date-time" }
          }
        }

        before do
          Project.create!(name: "Projeto Alpha", customer: customer)
          Project.create!(name: "Projeto Beta", customer: customer)
        end

        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna apenas projetos do tenant e não de outros tenants" do |example|
          outro_customer = Customer.create!(name: "Outra Empresa", slug: "outra-empresa")
          Project.create!(name: "Projeto Intruso", customer: outro_customer)

          submit_request(example.metadata)

          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body.size).to eq(2)
          expect(body.map { |p| p["name"] }).to include("Projeto Alpha", "Projeto Beta")
          expect(body.map { |p| p["name"] }).not_to include("Projeto Intruso")
          expect(body.first.keys).to include("id", "name", "api_key", "created_at")
        end
      end

      response "401", "Não autenticado — JWT ausente ou inválido" do
        let(:Authorization) { nil }

        it "retorna 401 sem autenticação" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end

    post "Cria um novo projeto associado ao tenant autenticado" do
      tags "Painel Admin — Projetos"
      security [ UserJwtAuth: [] ]
      consumes "application/json"
      produces "application/json"

      parameter name: :project_params, in: :body, schema: {
        type: :object,
        properties: {
          project: {
            type: :object,
            properties: {
              name: { type: :string, example: "Novo Projeto ERP" }
            },
            required: %w[name]
          }
        }
      }

      response "201", "Projeto criado com sucesso e api_key gerada automaticamente" do
        schema type: :object, properties: {
          id:      { type: :string, format: :uuid },
          name:    { type: :string },
          api_key: { type: :string }
        }

        let(:Authorization) { "Bearer #{jwt}" }
        let(:project_params) { { project: { name: "Novo Projeto ERP" } } }

        it "cria o projeto com api_key e o associa ao tenant correto" do |example|
          expect { submit_request(example.metadata) }.to change(Project, :count).by(1)
          expect(response).to have_http_status(:created)
          body = JSON.parse(response.body)
          expect(body["name"]).to eq("Novo Projeto ERP")
          expect(body["api_key"]).to be_present
          expect(Project.last.customer_id).to eq(customer.id)
        end
      end

      response "422", "Dados inválidos — nome ausente ou em branco" do
        let(:Authorization) { "Bearer #{jwt}" }
        let(:project_params) { { project: { name: "" } } }

        it "retorna 422 com mensagem de erro de validação" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unprocessable_entity)
          body = JSON.parse(response.body)
          expect(body["error"]).to eq("Falha na validação")
          expect(body["messages"]).to be_present
        end
      end

      response "401", "Não autenticado — não cria nenhum projeto" do
        let(:Authorization) { nil }
        let(:project_params) { { project: { name: "Projeto Fantasma" } } }

        it "retorna 401 sem criar projeto" do |example|
          expect { submit_request(example.metadata) }.not_to change(Project, :count)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end
end
