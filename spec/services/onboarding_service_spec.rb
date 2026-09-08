# spec/services/onboarding_service_spec.rb
require "rails_helper"

RSpec.describe OnboardingService, type: :service do
  let(:user) do
    User.create!(
      email:    "oauth@example.com",
      password: "password123"
    )
  end
  let(:organization_name) { "Minha Empresa" }

  subject(:call) { described_class.call(user: user, organization_name: organization_name) }

  # ---------------------------------------------------------------------------
  # Happy path
  # ---------------------------------------------------------------------------
  describe "sucesso" do
    it "retorna success? = true" do
      expect(call.success?).to be true
    end

    it "cria um Customer com o nome informado" do
      expect { call }.to change(Customer, :count).by(1)
      expect(call.customer.name).to eq "Minha Empresa"
    end

    it "gera um slug URL-safe a partir do nome" do
      expect(call.customer.slug).to eq "minha-empresa"
    end

    it "vincula o Customer ao usuário" do
      call
      expect(user.reload.customer).to be_a Customer
    end

    it "promove o usuário a admin_customer" do
      call
      expect(user.reload.role).to eq "admin_customer"
    end
  end

  # ---------------------------------------------------------------------------
  # Edge case — nome em branco
  # ---------------------------------------------------------------------------
  describe "nome em branco" do
    let(:organization_name) { "  " }

    it "retorna success? = false" do
      expect(call.success?).to be false
    end

    it "inclui mensagem de erro" do
      expect(call.errors).to include("O nome da organização não pode ficar em branco.")
    end

    it "não cria Customer" do
      expect { call }.not_to change(Customer, :count)
    end
  end

  # ---------------------------------------------------------------------------
  # Edge case — onboarding já concluído
  # ---------------------------------------------------------------------------
  describe "onboarding já concluído" do
    let(:existing_customer) { Customer.create!(name: "Já Existente", slug: "ja-existente") }
    let(:user) do
      User.create!(email: "done@example.com", password: "password123", customer: existing_customer)
    end

    it "retorna success? = false" do
      expect(call.success?).to be false
    end

    it "inclui mensagem de erro" do
      expect(call.errors).to include("Onboarding já foi concluído para este usuário.")
    end
  end

  # ---------------------------------------------------------------------------
  # Edge case — slug duplicado
  # ---------------------------------------------------------------------------
  describe "slug duplicado" do
    let(:organization_name) { "Empresa Duplicada" }

    before { Customer.create!(name: "Empresa Duplicada Original", slug: "empresa-duplicada") }

    it "retorna success? = true com slug sufixado" do
      expect(call.success?).to be true
      expect(call.customer.slug).to eq "empresa-duplicada-2"
    end
  end

  # ---------------------------------------------------------------------------
  # Edge case — nome com acentos e caracteres especiais
  # ---------------------------------------------------------------------------
  describe "nome com acentos" do
    let(:organization_name) { "Açaí & Tecnologia Ltda!" }

    it "gera slug sem acentos ou caracteres especiais" do
      expect(call.customer.slug).to eq "acai-tecnologia-ltda"
    end
  end
end
