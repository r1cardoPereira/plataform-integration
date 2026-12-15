# spec/requests/metrics_spec.rb
require "rails_helper"

RSpec.describe "Metrics (Prometheus)", type: :request do
  before do
    Observability::MetricsStore.reset!
  end

  after do
    ENV.delete("METRICS_AUTH_TOKEN")
  end

  describe "GET /metrics" do
    it "retorna métricas no formato texto Prometheus 0.0.4 incluindo contadores HTTP e eventos" do
      customer = Customer.create!(name: "Acme Metrics", slug: "acme-metrics")
      project = Project.create!(name: "Metrics Project", customer: customer)
      Event.create!(
        project: project,
        external_id: "evt_prom_1",
        event_type: "order.paid",
        payload: { ok: true }
      )

      get "/up"
      get "/metrics"

      expect(response).to have_http_status(:ok)
      expect(response.content_type).to include("text/plain")
      expect(response.body).to include("platform_up 1")
      expect(response.body).to include('platform_events_total{status="PENDING"} 1')
      expect(response.body).to include("platform_integrations_total")
      expect(response.body).to include("platform_agent_tokens_active")
      expect(response.body).to include("platform_http_requests_total")
    end

    it "exige Bearer token válido quando METRICS_AUTH_TOKEN está configurado" do
      ENV["METRICS_AUTH_TOKEN"] = "prom_secret_token_123"

      get "/metrics"
      expect(response).to have_http_status(:unauthorized)

      get "/metrics", headers: { "Authorization" => "Bearer wrong_token" }
      expect(response).to have_http_status(:unauthorized)

      get "/metrics", headers: { "Authorization" => "Bearer prom_secret_token_123" }
      expect(response).to have_http_status(:ok)
    end

    it "bloqueia IP público em produção sem METRICS_AUTH_TOKEN e libera IP privado" do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

      get "/metrics", env: { "REMOTE_ADDR" => "203.0.113.10" }
      expect(response).to have_http_status(:forbidden)

      get "/metrics", env: { "REMOTE_ADDR" => "10.0.0.5" }
      expect(response).to have_http_status(:ok)
    end
  end
end
