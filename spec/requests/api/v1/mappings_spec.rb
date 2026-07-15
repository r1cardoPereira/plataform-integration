# spec/requests/api/v1/mappings_spec.rb
require "swagger_helper"

RSpec.describe "API de Mapeamentos (Portal Admin)", type: :request do
  let(:customer)    { Customer.create!(name: "LogiHub", slug: "logihub") }
  let(:user)        { User.create!(email: "dev@logihub.com", password: "password123", customer: customer) }
  let(:project)     { Project.create!(name: "Core Pipeline", customer: customer) }
  let(:integration) do
    Integration.create!(
      project: project, name: "Webhook Destino", system_type: "webhook",
      credentials: { "url" => "https://hook.logihub.com", "token" => "tok_abc" }
    )
  end
  let(:jwt) { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }

  path "/api/v1/mappings" do
    get "Lista os mapeamentos do tenant autenticado" do
      tags "Painel Admin — Mapeamentos"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      response "200", "Lista de mapeamentos retornada com isolamento multitenant" do
        schema type: :array, items: {
          type: :object,
          properties: {
            id:             { type: :string, format: :uuid },
            name:           { type: :string },
            event_type:     { type: :string },
            rules:          { type: :object },
            integration_id: { type: :string, format: :uuid },
            created_at:     { type: :string, format: "date-time" }
          }
        }

        before do
          Mapping.create!(
            integration: integration, name: "Mapeamento Entrega",
            event_type: "delivery_completed",
            rules: { "order_id" => "$.payload.order_id" }
          )
        end

        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna mapeamentos do tenant e exclui os de outros tenants" do |example|
          outro = Customer.create!(name: "Corp Alheia", slug: "corp-alheia")
          outro_proj = Project.create!(name: "Outro Proj", customer: outro)
          outro_int  = Integration.create!(
            project: outro_proj, name: "Webhook Alheio", system_type: "webhook",
            credentials: { "url" => "https://x.com" }
          )
          Mapping.create!(integration: outro_int, name: "Mapeamento Intruso",
                          event_type: "test", rules: { "a" => "b" })

          submit_request(example.metadata)

          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body.size).to eq(1)
          expect(body.first["name"]).to eq("Mapeamento Entrega")
          expect(body.first.keys).to include("id", "name", "event_type", "rules", "integration_id", "created_at")
          expect(body.map { |m| m["name"] }).not_to include("Mapeamento Intruso")
        end
      end

      response "401", "Não autenticado — JWT ausente ou inválido" do
        let(:Authorization) { nil }

        it "retorna 401" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end

    post "Cria um novo mapeamento para uma integração do tenant" do
      tags "Painel Admin — Mapeamentos"
      security [ UserJwtAuth: [] ]
      consumes "application/json"
      produces "application/json"

      parameter name: :mapping_params, in: :body, schema: {
        type: :object,
        properties: {
          mapping: {
            type: :object,
            properties: {
              integration_id: { type: :string, format: :uuid, description: "Deve pertencer ao tenant autenticado" },
              name:           { type: :string, example: "Mapeamento Pedido" },
              event_type:     { type: :string, example: "order_created" },
              rules:          { type: :object, example: { destination_field: "$.payload.id" } }
            },
            required: %w[integration_id name event_type rules]
          }
        }
      }

      response "201", "Mapeamento criado com sucesso" do
        schema type: :object, properties: {
          id:         { type: :string, format: :uuid },
          name:       { type: :string },
          event_type: { type: :string }
        }

        let(:Authorization) { "Bearer #{jwt}" }
        let(:mapping_params) do
          {
            mapping: {
              integration_id: integration.id, name: "Mapeamento Pedido",
              event_type: "order_created",
              rules: { "destination_field" => "$.payload.id" }
            }
          }
        end

        it "cria o mapeamento e retorna 201 Created" do |example|
          expect { submit_request(example.metadata) }.to change(Mapping, :count).by(1)
          expect(response).to have_http_status(:created)
          body = JSON.parse(response.body)
          expect(body["name"]).to eq("Mapeamento Pedido")
          expect(body["event_type"]).to eq("order_created")
        end
      end

      response "404", "integration_id de outro tenant — isolamento multitenant" do
        let(:Authorization) { "Bearer #{jwt}" }
        let(:mapping_params) do
          outro_int = Integration.create!(
            project: Project.create!(name: "Alheio", customer: Customer.create!(name: "X Corp", slug: "x-corp")),
            name: "Int Alheia", system_type: "webhook", credentials: { "url" => "https://x.com" }
          )
          { mapping: { integration_id: outro_int.id, name: "Hack", event_type: "evt", rules: { "a" => "b" } } }
        end

        it "retorna 404 sem criar mapeamento" do |example|
          expect { submit_request(example.metadata) }.not_to change(Mapping, :count)
          expect(response).to have_http_status(:not_found)
        end
      end

      response "422", "rules vazio — falha de validação" do
        let(:Authorization) { "Bearer #{jwt}" }
        let(:mapping_params) do
          { mapping: { integration_id: integration.id, name: "Vazio", event_type: "test", rules: {} } }
        end

        it "retorna 422 com mensagem de validação" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unprocessable_entity)
          expect(JSON.parse(response.body)["messages"]).to be_present
        end
      end

      response "401", "Não autenticado" do
        let(:Authorization) { nil }
        let(:mapping_params) do
          { mapping: { integration_id: integration.id, name: "Fantasma", event_type: "test", rules: { "a" => "b" } } }
        end

        it "retorna 401 sem criar mapeamento" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end
end
