# spec/requests/api/v1/integrations_spec.rb
require "swagger_helper"

RSpec.describe "API de Integrações (Portal Admin)", type: :request do
  let(:customer)          { Customer.create!(name: "TechCorp", slug: "techcorp") }
  let(:user)              { User.create!(email: "ops@techcorp.com", password: "password123", customer: customer) }
  let(:project)           { Project.create!(name: "Hub Central", customer: customer) }
  let(:jwt)               { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }
  let(:valid_credentials) { { "url" => "https://hook.example.com", "token" => "abc123" } }

  path "/api/v1/integrations" do
    get "Lista as integrações do tenant autenticado" do
      tags "Painel Admin — Integrações"
      security [ UserJwtAuth: [] ]
      produces "application/json"

      response "200", "Lista de integrações retornada com segredos mascarados" do
        schema type: :array, items: {
          type: :object,
          properties: {
            id:          { type: :string, format: :uuid },
            name:        { type: :string },
            system_type: { type: :string, enum: %w[webhook supabase slack salesforce sap] },
            active:      { type: :boolean },
            created_at:  { type: :string, format: "date-time" }
          }
        }

        before do
          Integration.create!(
            project: project, name: "Webhook Alpha", system_type: "webhook",
            active: true, credentials: valid_credentials
          )
        end

        let(:Authorization) { "Bearer #{jwt}" }

        it "retorna integrações do tenant mascarando segredos e isolando outros tenants" do |example|
          outro = Customer.create!(name: "Outra Corp", slug: "outra-corp")
          outro_project = Project.create!(name: "Projeto Alheio", customer: outro)
          Integration.create!(project: outro_project, name: "Integração Alheia",
                              system_type: "webhook", credentials: valid_credentials)

          submit_request(example.metadata)

          expect(response).to have_http_status(:ok)
          body = JSON.parse(response.body)
          expect(body.size).to eq(1)
          expect(body.first.keys).to include("credentials")
          expect(body.first.keys).not_to include("credentials_ciphertext")
          expect(body.first.dig("credentials", "url")).to eq("https://hook.example.com")
          expect(body.first.dig("credentials", "token")).to eq(BaseConnector::MASK_PLACEHOLDER)
          expect(body.map { |i| i["name"] }).not_to include("Integração Alheia")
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

    post "Cria uma nova integração associada a um projeto do tenant" do
      tags "Painel Admin — Integrações"
      security [ UserJwtAuth: [] ]
      consumes "application/json"
      produces "application/json"

      parameter name: :integration_params, in: :body, schema: {
        type: :object,
        properties: {
          integration: {
            type: :object,
            properties: {
              project_id:  { type: :string, format: :uuid, description: "Deve pertencer ao tenant autenticado" },
              name:        { type: :string, example: "Supabase Events" },
              system_type: { type: :string, enum: %w[webhook supabase slack salesforce sap], example: "supabase" },
              credentials: { type: :object, example: { project_url: "https://demo.supabase.co", api_key: "secret", table: "events" } }
            },
            required: %w[project_id name system_type credentials]
          }
        }
      }

      response "201", "Integração criada com sucesso" do
        schema type: :object, properties: {
          id:          { type: :string, format: :uuid },
          name:        { type: :string },
          system_type: { type: :string }
        }

        let(:Authorization) { "Bearer #{jwt}" }
        let(:integration_params) do
          {
            integration: {
              project_id: project.id, name: "Supabase Events", system_type: "supabase",
              credentials: { "project_url" => "https://demo.supabase.co", "api_key" => "secret_key", "table" => "events" }
            }
          }
        end

        it "cria a integração com segredos mascarados na resposta e retorna 201 Created" do |example|
          expect { submit_request(example.metadata) }.to change(Integration, :count).by(1)
          expect(response).to have_http_status(:created)
          body = JSON.parse(response.body)
          expect(body["name"]).to eq("Supabase Events")
          expect(body["system_type"]).to eq("supabase")
          expect(body.dig("credentials", "api_key")).to eq(BaseConnector::MASK_PLACEHOLDER)
          expect(body.dig("credentials", "table")).to eq("events")
        end
      end

      response "404", "project_id não pertence ao tenant — isolamento multitenant" do
        let(:Authorization) { "Bearer #{jwt}" }
        let(:integration_params) do
          outro_project = Project.create!(
            name: "Projeto Alheio",
            customer: Customer.create!(name: "Corp X", slug: "corp-x")
          )
          { integration: { project_id: outro_project.id, name: "Hack", system_type: "webhook",
                           credentials: valid_credentials } }
        end

        it "retorna 404 sem criar registro" do |example|
          expect { submit_request(example.metadata) }.not_to change(Integration, :count)
          expect(response).to have_http_status(:not_found)
        end
      end

      response "422", "system_type inválido — falha de validação" do
        let(:Authorization) { "Bearer #{jwt}" }
        let(:integration_params) do
          { integration: { project_id: project.id, name: "Conector Bizarro",
                           system_type: "sistema_inexistente", credentials: valid_credentials } }
        end

        it "retorna 422 com mensagem de validação" do |example|
          submit_request(example.metadata)
          expect(response).to have_http_status(:unprocessable_entity)
          expect(JSON.parse(response.body)["messages"]).to be_present
        end
      end

      response "401", "Não autenticado — não cria integração" do
        let(:Authorization) { nil }
        let(:integration_params) do
          { integration: { project_id: project.id, name: "Fantasma", system_type: "webhook",
                           credentials: valid_credentials } }
        end

        it "retorna 401 sem criar registro" do |example|
          expect { submit_request(example.metadata) }.not_to change(Integration, :count)
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end

  describe "PATCH /api/v1/integrations/:id e POST /api/v1/integrations/:id/test" do
    let!(:slack_integration) do
      Integration.create!(
        project: project,
        name: "Slack Ops",
        system_type: "slack",
        credentials: {
          "webhook_url" => "https://hooks.slack.com/services/T1/B2/SECRET",
          "channel_label" => "#ops"
        }
      )
    end

    it "preserva segredos mascarados ao atualizar outros campos" do
      patch "/api/v1/integrations/#{slack_integration.id}",
            headers: { "Authorization" => "Bearer #{jwt}" },
            params: {
              integration: {
                name: "Slack Engenharia",
                credentials: {
                  "webhook_url" => BaseConnector::MASK_PLACEHOLDER,
                  "channel_label" => "#eng-alerts"
                }
              }
            }

      expect(response).to have_http_status(:ok)
      slack_integration.reload
      expect(slack_integration.name).to eq("Slack Engenharia")
      expect(slack_integration.credentials["webhook_url"]).to eq("https://hooks.slack.com/services/T1/B2/SECRET")
      expect(slack_integration.credentials["channel_label"]).to eq("#eng-alerts")
    end

    it "delega o teste de conexão ao conector correspondente" do
      stub_request(:post, "https://hooks.slack.com/services/T1/B2/SECRET")
        .to_return(status: 200, body: "ok")

      post "/api/v1/integrations/#{slack_integration.id}/test",
           headers: { "Authorization" => "Bearer #{jwt}" }

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["success"]).to be true
      expect(body["system_type"]).to eq("slack")
    end
  end
end
