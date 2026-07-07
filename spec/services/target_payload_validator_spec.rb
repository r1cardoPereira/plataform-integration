# spec/services/target_payload_validator_spec.rb
require 'rails_helper'

RSpec.describe TargetPayloadValidator, type: :service do
  let(:validation_rules) do
    {
      required: [ 'lead_id', 'email', 'active' ],
      types: {
        lead_id: 'integer',
        email: 'string',
        active: 'boolean',
        tags: 'array'
      },
      max_lengths: {
        email: 30
      }
    }
  end

  describe '#validate!' do
    it 'retorna true e sem erros se o payload cumprir rigorosamente o contrato de destino' do
      valid_payload = {
        'lead_id' => 4500,
        'email' => 'sucesso@provedor.com',
        'active' => true,
        'tags' => [ 'vip', 'lead-qualificado' ]
      }

      validator = described_class.new(valid_payload, validation_rules)

      # --- CORREÇÃO: Deixar apenas a asserção real do RSpec ---
      expect(validator.validate!).to be true
      expect(validator.errors).to be_empty
    end

    it 'captura erros de campos obrigatórios ausentes ou vazios' do
      invalid_payload = {
        'lead_id' => 123,
        'email' => ' ', # Em branco
        'active' => false
      }

      validator = described_class.new(invalid_payload, validation_rules)
      expect(validator.validate!).to be false
      expect(validator.errors).to include("O campo obrigatório 'email' está ausente ou em branco.")
    end

    it 'captura divergências e erros de tipos de dados básicos' do
      invalid_payload = {
        'lead_id' => 'nao_sou_um_numero', # Deveria ser integer
        'email' => 'teste@email.com',
        'active' => 'true' # É uma String, deveria ser Boolean puro
      }

      validator = described_class.new(invalid_payload, validation_rules)
      expect(validator.validate!).to be false
      expect(validator.errors.size).to eq(2)
      expect(validator.errors.first).to include("deveria ser do tipo Integer")
    end

    it 'barra payloads que ultrapassam o limite máximo de caracteres permitido' do
      invalid_payload = {
        'lead_id' => 777,
        'email' => 'um_email_absurdamente_longo_para_estourar_o_teste_do_validador@provedor.com',
        'active' => true
      }

      validator = described_class.new(invalid_payload, validation_rules)
      expect(validator.validate!).to be false
      expect(validator.errors.first).to include("excede o limite máximo de 30 caracteres")
    end
  end
end
