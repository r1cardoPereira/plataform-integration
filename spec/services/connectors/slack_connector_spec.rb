# spec/services/connectors/slack_connector_spec.rb
require "rails_helper"

RSpec.describe Connectors::SlackConnector, type: :service do
  let(:customer) { Customer.create!(name: "Slack Corp", slug: "slack-corp") }
  let(:project)  { Project.create!(name: "Alerts Hub", customer: customer) }
  let(:event)    { Event.create!(project: project, external_id: "evt_slk_1", event_type: "order.paid", payload: { id: 1 }) }
  let(:job_log)  { event.jobs.create!(status: "pending") }
  let(:payload)  { { order_id: "ORD-77", amount: "299.00", customer: "Acme" } }

  let(:integration) do
    Integration.create!(
      project: project,
      name: "Canal Ops Slack",
      system_type: "slack",
      credentials: {
        "webhook_url"   => "https://hooks.slack.com/services/T123/B456/XYZ",
        "channel_label" => "#ops-alerts",
        "title_prefix"  => "Pedido Pago"
      }
    )
  end

  subject(:connector) { described_class.new(integration, payload, job_log) }

  describe "#deliver!" do
    it "envia payload formatado em Block Kit e marca job como success" do
      stub_request(:post, "https://hooks.slack.com/services/T123/B456/XYZ")
        .to_return(status: 200, body: "ok")

      result = connector.deliver!

      expect(result).to be true
      expect(job_log.reload.status).to eq("success")
      expect(job_log.error_message).to include("#ops-alerts")
      expect(WebMock).to have_requested(:post, "https://hooks.slack.com/services/T123/B456/XYZ")
        .with { |req|
          parsed = JSON.parse(req.body)
          parsed["blocks"].first["text"]["text"] == "Pedido Pago" &&
            parsed["blocks"].second["fields"].size == 3
        }
    end

    it "marca job como failed quando o Slack responde erro 404" do
      stub_request(:post, "https://hooks.slack.com/services/T123/B456/XYZ")
        .to_return(status: 404, body: "no_service")

      result = connector.deliver!

      expect(result).to be false
      expect(job_log.reload.status).to eq("failed")
      expect(job_log.error_message).to include("HTTP 404")
    end
  end

  describe "#test_connection!" do
    it "dispara mensagem de teste e retorna sucesso" do
      stub_request(:post, "https://hooks.slack.com/services/T123/B456/XYZ")
        .to_return(status: 200, body: "ok")

      result = described_class.new(integration).test_connection!

      expect(result[:success]).to be true
      expect(result[:details][:channel]).to eq("#ops-alerts")
    end
  end
end
