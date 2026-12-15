# spec/services/outbound_url_guard_spec.rb
require "rails_helper"

RSpec.describe OutboundUrlGuard do
  describe ".validate!" do
    context "quando o esquema ou a URL é inválida" do
      it "bloqueia esquemas não-HTTP(S) e URLs malformadas mesmo sem enforcement de rede" do
        invalid_urls = [
          "file:///etc/passwd",
          "ftp://example.com/resource",
          "javascript:alert(1)",
          "not a valid url",
          ""
        ]

        invalid_urls.each do |url|
          expect {
            described_class.validate!(url, enforce: false)
          }.to raise_error(OutboundUrlGuard::BlockedUrlError)
        end
      end
    end

    context "quando o enforcement está ativo (produção)" do
      it "bloqueia endpoints de metadata de nuvem, loopback, RFC1918, IPv6 internos e IPv4-mapped" do
        blocked_urls = [
          "http://169.254.169.254/latest/meta-data/",
          "http://127.0.0.1:3000/admin",
          "http://[::1]:3000/admin",
          "http://localhost/health",
          "http://api.localhost/health",
          "http://10.0.0.5/hook",
          "http://172.16.0.10/hook",
          "http://192.168.1.1/hook",
          "http://[fc00::1]/hook",
          "http://[fe80::1]/hook",
          "http://[::ffff:169.254.169.254]/latest/meta-data/",
          "http://metadata.google.internal/computeMetadata/v1/",
          "http://db.local:5432/"
        ]

        blocked_urls.each do |url|
          expect {
            described_class.validate!(url, enforce: true)
          }.to raise_error(OutboundUrlGuard::BlockedUrlError), "Esperado bloqueio SSRF para #{url}"
        end
      end

      it "bloqueia hostname público cujo DNS resolve para IP privado (DNS rebinding)" do
        allow(Resolv).to receive(:getaddresses).with("evil.example").and_return([ "10.0.0.8" ])

        expect {
          described_class.validate!("https://evil.example/webhook", enforce: true)
        }.to raise_error(OutboundUrlGuard::BlockedUrlError, /10\.0\.0\.8/)
      end

      it "bloqueia hostname que não resolve nenhum endereço IP" do
        allow(Resolv).to receive(:getaddresses).with("nx.example").and_return([])

        expect {
          described_class.validate!("https://nx.example/webhook", enforce: true)
        }.to raise_error(OutboundUrlGuard::BlockedUrlError, /não resolveu/)
      end

      it "permite IP público literal e hostname resolvendo para IP público" do
        allow(Resolv).to receive(:getaddresses).with("hooks.example.com").and_return([ "93.184.216.34" ])

        literal_uri = described_class.validate!("https://93.184.216.34/webhook", enforce: true)
        dns_uri = described_class.validate!("https://hooks.example.com/events", enforce: true)

        expect(literal_uri.host).to eq("93.184.216.34")
        expect(dns_uri.host).to eq("hooks.example.com")
      end
    end
  end

  describe ".enforced?" do
    after do
      ENV.delete("ALLOW_PRIVATE_NETWORK_CONNECTORS")
    end

    it "ativa em produção por padrão e respeita opt-out via ALLOW_PRIVATE_NETWORK_CONNECTORS=true" do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
      ENV.delete("ALLOW_PRIVATE_NETWORK_CONNECTORS")
      expect(described_class.enforced?).to be(true)

      ENV["ALLOW_PRIVATE_NETWORK_CONNECTORS"] = "true"
      expect(described_class.enforced?).to be(false)
    end

    it "permanece desativado em ambiente de teste" do
      expect(described_class.enforced?).to be(false)
    end
  end

  describe "integração com WebhookAdapterConnector" do
    it "impede chamada HTTP externa e retorna erro SSRF em test_connection! quando ativo" do
      customer = Customer.create!(name: "Tenant SSRF", slug: "tenant-ssrf")
      project = Project.create!(name: "Projeto SSRF", customer: customer)
      integration = Integration.create!(
        project: project,
        name: "Metadata Probe",
        system_type: "webhook",
        credentials: { "url" => "http://169.254.169.254/latest/meta-data/" }
      )
      allow(described_class).to receive(:enforced?).and_return(true)
      expect(Net::HTTP).not_to receive(:new)

      result = WebhookAdapterConnector.new(integration).test_connection!

      expect(result[:success]).to be(false)
      expect(result[:message]).to match(/SSRF/)
    end
  end

  describe ".build_http" do
    it "fixa http.ipaddr no IP público validado preservando uri.host para TLS SNI" do
      allow(Resolv).to receive(:getaddresses).with("hooks.example.com").and_return([ "93.184.216.34" ])

      uri, http = described_class.build_http("https://hooks.example.com/webhook", enforce: true)

      expect(uri.host).to eq("hooks.example.com")
      expect(http.address).to eq("hooks.example.com")
      expect(http.ipaddr).to eq("93.184.216.34")
      expect(http.use_ssl?).to be(true)
    end
  end
end
