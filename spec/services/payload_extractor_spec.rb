# spec/services/payload_extractor_spec.rb
require 'rails_helper'

RSpec.describe PayloadExtractor, type: :service do
  let(:complex_payload) do
    {
      'id' => 'evt_999',
      'transaction' => {
        'amount' => 250.75,
        'buyer' => {
          'name' => 'António Pires',
          'email' => 'antonio@email.com'
        }
      },
      'metadata' => {
        'environment' => 'production'
      }
    }
  end

  subject { described_class.new(complex_payload) }

  describe '#value_at' do
    it 'consegue extrair chaves localizadas na raiz do JSON' do
      expect(subject.value_at('id')).to eq('evt_999')
    end

    it 'consegue navegar por múltiplos níveis usando dot-notation' do
      expect(subject.value_at('transaction.amount')).to eq(250.75)
      expect(subject.value_at('transaction.buyer.name')).to eq('António Pires')
    end

    it 'retorna nil de forma segura para chaves inexistentes no meio do caminho' do
      expect(subject.value_at('transaction.buyer.phone')).to be_nil
      expect(subject.value_at('company.address.street')).to be_nil
    end

    it 'retorna nil graciosamente se o caminho for em branco' do
      expect(subject.value_at('')).to be_nil
      expect(subject.value_at(nil)).to be_nil
    end
  end

  describe '#extract_by_rules' do
    it 'cria um novo payload formatado com base nas regras de extração' do
      rules = [
        { source: 'id', target: 'order_identifier' },
        { source: 'transaction.buyer.email', target: 'customer_email' },
        { source: 'transaction.amount', target: 'total_price' }
      ]

      result = subject.extract_by_rules(rules)

      expect(result).to eq({
        'order_identifier' => 'evt_999',
        'customer_email' => 'antonio@email.com',
        'total_price' => 250.75
      })
    end

    it 'ignora regras com mapeamentos inválidos ou incompletos sem quebrar' do
      rules = [
        { source: 'id', target: '' },
        { source: 'transaction.non_existent', target: 'missing_field' }
      ]

      result = subject.extract_by_rules(rules)
      expect(result).to eq({ 'missing_field' => nil })
    end
  end
end
