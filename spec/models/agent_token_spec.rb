# spec/models/agent_token_spec.rb
require "rails_helper"

RSpec.describe AgentToken, type: :model do
  let(:customer) { Customer.create!(name: "Acme AI", slug: "acme-ai") }
  let(:user)     { User.create!(email: "admin@acme.ai", password: "password123", customer: customer, role: :admin_customer) }

  describe ".generate_for! e .authenticate" do
    it "gera token pi_mcp_ salvando apenas SHA-256 e autentica enquanto ativo" do
      record, raw = described_class.generate_for!(
        customer: customer,
        user:     user,
        name:     "Claude Desktop",
        scopes:   %w[events:read connectors:read]
      )

      expect(raw).to start_with("pi_mcp_")
      expect(record.token_digest).to eq(Digest::SHA256.hexdigest(raw))
      expect(record.token_digest).not_to include(raw)

      authenticated = described_class.authenticate(raw)
      expect(authenticated&.id).to eq(record.id)
      expect(authenticated.reload.last_used_at).to be_present
    end

    it "rejeita tokens revogados ou expirados" do
      revoked, raw_revoked = described_class.generate_for!(customer: customer, name: "Revogado")
      revoked.revoke!

      _, raw_expired = described_class.generate_for!(
        customer: customer, name: "Expirado", expires_at: 1.minute.ago
      )

      expect(described_class.authenticate(raw_revoked)).to be_nil
      expect(described_class.authenticate(raw_expired)).to be_nil
      expect(described_class.authenticate("Bearer errado")).to be_nil
    end
  end

  describe "validações de escopo" do
    it "recusa lista vazia ou escopo desconhecido" do
      expect {
        described_class.generate_for!(customer: customer, name: "Inválido", scopes: [ "admin:all" ])
      }.to raise_error(ActiveRecord::RecordInvalid)

      expect {
        described_class.generate_for!(customer: customer, name: "Vazio", scopes: [])
      }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end
end
