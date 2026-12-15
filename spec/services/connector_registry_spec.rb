# spec/services/connector_registry_spec.rb
require "rails_helper"

RSpec.describe ConnectorRegistry, type: :service do
  let(:customer) { Customer.create!(name: "Registry Corp", slug: "registry-corp") }
  let(:project)  { Project.create!(name: "Registry Hub", customer: customer) }

  describe ".keys e .catalog" do
    it "registra os conectores oficiais incluindo webhook, supabase, slack, salesforce e sap" do
      keys = described_class.keys

      expect(keys).to include("webhook", "supabase", "slack", "salesforce", "sap")
    end

    it "retorna metadados completos com schemas de credenciais no catálogo" do
      catalog = described_class.catalog
      supabase = catalog.find { |item| item[:key] == "supabase" }
      salesforce = catalog.find { |item| item[:key] == "salesforce" }
      sap = catalog.find { |item| item[:key] == "sap" }

      expect(supabase).to be_present
      expect(supabase[:label]).to eq("Supabase (PostgREST)")
      expect(supabase[:category]).to eq("database")
      field_names = supabase[:credential_fields].map { |field| field[:name] }
      expect(field_names).to include("project_url", "api_key", "table", "write_mode")
      on_conflict_field = supabase[:credential_fields].find { |field| field[:name] == "on_conflict" }
      expect(on_conflict_field[:visible_when]).to eq({ field: "write_mode", equals: "upsert" })

      auth_field = salesforce[:credential_fields].find { |field| field[:name] == "auth_strategy" }
      expect(auth_field[:options].map { |opt| opt[:value] }).to eq(%w[oauth_webflow refresh_token username_password])
      refresh_field = salesforce[:credential_fields].find { |field| field[:name] == "refresh_token" }
      expect(refresh_field[:visible_when]).to eq({ field: "auth_strategy", equals: "refresh_token" })
      username_field = salesforce[:credential_fields].find { |field| field[:name] == "username" }
      expect(username_field[:visible_when]).to eq({ field: "auth_strategy", equals: "username_password" })

      rfc_field = sap[:credential_fields].find { |field| field[:name] == "function_module" }
      expect(rfc_field[:visible_when]).to eq({ field: "connection_type", equals: "rfc" })
    end
  end

  describe ".build" do
    it "instancia a classe correta para a integração informada" do
      integration = Integration.create!(
        project: project,
        name: "Supabase Tenant",
        system_type: "supabase",
        credentials: { "project_url" => "https://demo.supabase.co", "api_key" => "secret", "table" => "events" }
      )

      connector = described_class.build(integration, { ok: true })

      expect(connector).to be_a(Connectors::SupabaseConnector)
    end

    it "dispara UnknownConnectorError para chave desconhecida" do
      expect {
        described_class.fetch("inexistente")
      }.to raise_error(ConnectorRegistry::UnknownConnectorError, /system_type desconhecido/)
    end
  end

  describe ".mask_credentials e .merge_credentials" do
    it "mascara apenas campos secretos deixando campos não-secretos legíveis" do
      masked = described_class.mask_credentials(
        "supabase",
        { "project_url" => "https://demo.supabase.co", "api_key" => "super_secret_key", "table" => "events" }
      )

      expect(masked["project_url"]).to eq("https://demo.supabase.co")
      expect(masked["table"]).to eq("events")
      expect(masked["api_key"]).to eq(BaseConnector::MASK_PLACEHOLDER)
    end

    it "preserva o segredo existente quando o update envia máscara ou string vazia" do
      existing = { "url" => "https://old.example.com", "token" => "real_token", "signing_secret" => "real_hmac" }
      incoming = { "url" => "https://new.example.com", "token" => BaseConnector::MASK_PLACEHOLDER, "signing_secret" => "" }

      merged = described_class.merge_credentials("webhook", existing, incoming)

      expect(merged["url"]).to eq("https://new.example.com")
      expect(merged["token"]).to eq("real_token")
      expect(merged["signing_secret"]).to eq("real_hmac")
    end
  end
end
