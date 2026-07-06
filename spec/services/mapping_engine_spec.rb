# spec/services/mapping_engine_spec.rb
require 'rails_helper'

RSpec.describe MappingEngine, type: :service do
  let(:customer) { Customer.create!(name: 'Logística S/A', slug: 'log-sa') }
  let(:project) { Project.create!(name: 'Integração CRM', customer: customer) }

  let(:integration) do
    Integration.create!(
      project: project,
      name: 'Salesforce Outbound',
      system_type: 'salesforce',
      encrypted_credentials: { token: 'abc' }
    )
  end

  let!(:mapping) do
    Mapping.create!(
      integration: integration,
      name: 'Mapeamento Motoristas',
      event_type: 'delivery_completed',
      rules: {
        target_object: 'Contact',
        fields: [
          { source: 'driver.first_name', target: 'FirstName', transform: 'UPPERCASE' },
          { source: 'driver.last_name', target: 'LastName', transform: 'LOWERCASE' },
          { source: 'metadata.created_at', target: 'Birthdate__c', transform: 'FORMAT_DATE' },
          { source: 'order_id', target: 'ExternalID__c', transform: 'NONE' }
        ]
      }
    )
  end

  let(:event) do
    Event.create!(
      project: project,
      external_id: 'evt_12345',
      event_type: 'delivery_completed',
      payload: {
        order_id: 'ORD-999',
        driver: { first_name: 'jose', last_name: 'PEREIRA' },
        metadata: { created_at: '2026-07-06T14:30:00Z' }
      }
    )
  end

  describe '#execute!' do
    it 'processa o payload bruto aplicando as regras de transformação com sucesso' do
      engine = MappingEngine.new(event)
      result = engine.execute!

      expect(result).not_to be_empty
      output_data = result.first[:payload][:data]

      # Valida transformação UPPERCASE
      expect(output_data['FirstName']).to eq('JOSE')

      # Valida transformação LOWERCASE
      expect(output_data['LastName']).to eq('pereira')

      # Valida transformação FORMAT_DATE
      expect(output_data['Birthdate__c']).to eq('2026-07-06')

      # Valida extração de nó raiz sem transformação
      expect(output_data['ExternalID__c']).to eq('ORD-999')

      # Valida se os status do evento e do job histórico foram salvos com sucesso
      expect(event.reload.status).to eq('SUCCESS')
      expect(event.jobs.count).to eq(1)
      expect(event.jobs.first.status).to eq('success')
    end
  end
end
