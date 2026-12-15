# spec/services/connectors/supabase_connector_spec.rb
require "rails_helper"

RSpec.describe Connectors::SupabaseConnector, type: :service do
  let(:customer) { Customer.create!(name: "Supabase Corp", slug: "supabase-corp") }
  let(:project)  { Project.create!(name: "Tenant DB", customer: customer) }
  let(:event)    { Event.create!(project: project, external_id: "evt_sb_1", event_type: "order.paid", payload: { id: 1 }) }
  let(:job_log)  { event.jobs.create!(status: "pending") }
  let(:payload)  { { external_id: "ord_99", total: 149.9 } }

  describe "#deliver!" do
    context "modo insert padrão" do
      let(:integration) do
        Integration.create!(
          project: project,
          name: "Supabase Orders",
          system_type: "supabase",
          credentials: {
            "project_url" => "https://demo.supabase.co",
            "api_key"     => "service_role_secret",
            "table"       => "order_events",
            "write_mode"  => "insert"
          }
        )
      end

      it "envia POST para PostgREST com headers apikey/Bearer/Prefer e marca sucesso" do
        stub_request(:post, "https://demo.supabase.co/rest/v1/order_events")
          .to_return(status: 201, body: "[{\"id\":1}]", headers: {})

        connector = described_class.new(integration, payload, job_log)
        result = connector.deliver!

        expect(result).to be true
        expect(job_log.reload.status).to eq("success")
        expect(WebMock).to have_requested(:post, "https://demo.supabase.co/rest/v1/order_events")
          .with(
            body: payload.to_json,
            headers: {
              "apikey" => "service_role_secret",
              "Authorization" => "Bearer service_role_secret",
              "Prefer" => "return=representation"
            }
          )
      end
    end

    context "modo upsert com on_conflict e schema customizado" do
      let(:integration) do
        Integration.create!(
          project: project,
          name: "Supabase Upsert",
          system_type: "supabase",
          credentials: {
            "project_url" => "https://demo.supabase.co",
            "api_key"     => "service_role_secret",
            "table"       => "order_events",
            "schema"      => "analytics",
            "write_mode"  => "upsert",
            "on_conflict" => "external_id"
          }
        )
      end

      it "inclui on_conflict, resolution=merge-duplicates e Content-Profile" do
        stub_request(:post, "https://demo.supabase.co/rest/v1/order_events?on_conflict=external_id")
          .to_return(status: 200, body: "[]", headers: {})

        connector = described_class.new(integration, payload, job_log)
        result = connector.deliver!

        expect(result).to be true
        expect(WebMock).to have_requested(:post, "https://demo.supabase.co/rest/v1/order_events?on_conflict=external_id")
          .with(
            headers: {
              "Prefer" => "resolution=merge-duplicates,return=representation",
              "Content-Profile" => "analytics"
            }
          )
      end
    end

    context "quando o nome da tabela é inválido (proteção contra path traversal)" do
      let(:integration) do
        Integration.create!(
          project: project,
          name: "Supabase Inválido",
          system_type: "supabase",
          credentials: {
            "project_url" => "https://demo.supabase.co",
            "api_key"     => "secret",
            "table"       => "../auth/users"
          }
        )
      end

      it "rejeita localmente sem disparar requisição HTTP" do
        connector = described_class.new(integration, payload, job_log)
        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq("failed")
        expect(job_log.error_message).to include("Nome de tabela inválido")
      end
    end

    context "quando o Supabase responde com HTTP 401" do
      let(:integration) do
        Integration.create!(
          project: project,
          name: "Supabase Unauthorized",
          system_type: "supabase",
          credentials: {
            "project_url" => "https://demo.supabase.co",
            "api_key"     => "wrong_key",
            "table"       => "order_events"
          }
        )
      end

      it "marca o job como failed e registra o código HTTP" do
        stub_request(:post, "https://demo.supabase.co/rest/v1/order_events")
          .to_return(status: 401, body: "Invalid API key")

        connector = described_class.new(integration, payload, job_log)
        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq("failed")
        expect(job_log.error_message).to include("HTTP 401")
      end
    end
  end

  describe "#test_connection!" do
    let(:integration) do
      Integration.create!(
        project: project,
        name: "Supabase Test",
        system_type: "supabase",
        credentials: {
          "project_url" => "https://demo.supabase.co",
          "api_key"     => "service_role_secret",
          "table"       => "order_events"
        }
      )
    end

    it "valida leitura de amostra via GET limit=1" do
      stub_request(:get, "https://demo.supabase.co/rest/v1/order_events?select=*&limit=1")
        .to_return(status: 200, body: "[]")

      result = described_class.new(integration).test_connection!

      expect(result[:success]).to be true
      expect(result[:details][:table]).to eq("order_events")
    end
  end
end
