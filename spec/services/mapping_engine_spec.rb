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

      # MappingEngine NÃO mais atualiza status do evento nem cria Jobs diretamente.
      # Isso é responsabilidade do ProcessEventJob via EventLifecycleManager (Issue #8).
      # O evento deve permanecer em PENDING até o ProcessEventJob chamar finalize!
      expect(event.reload.status).to eq('PENDING')
      expect(event.jobs.count).to eq(0)
    end

    it 'retorna array vazio quando não há mapeamentos para o event_type' do
      event_sem_mapping = Event.create!(
        project: project,
        external_id: 'evt_sem_mapping',
        event_type: 'tipo_sem_mapeamento',
        payload: { data: 'qualquer' }
      )

      result = MappingEngine.new(event_sem_mapping).execute!

      expect(result).to eq([])
      # Status permanece PENDING — ProcessEventJob finaliza via EventLifecycleManager
      expect(event_sem_mapping.reload.status).to eq('PENDING')
    end

    context 'quando o mapping possui regras de validação' do
      let!(:mapping_com_validacao) do
        Mapping.create!(
          integration: integration,
          name: 'Mapeamento Com Validação',
          event_type: 'delivery_validated',
          rules: {
            target_object: 'Lead',
            fields: [
              { source: 'driver.first_name', target: 'FirstName', transform: 'UPPERCASE' }
            ],
            required: [ 'FirstName' ],
            types: { 'FirstName' => 'string' }
          }
        )
      end

      it 'inclui o mapping no resultado quando o payload é válido' do
        event_valido = Event.create!(
          project: project,
          external_id: 'evt_valido',
          event_type: 'delivery_validated',
          payload: { driver: { first_name: 'carlos' } }
        )

        result = MappingEngine.new(event_valido).execute!
        expect(result).not_to be_empty
        expect(result.first[:payload][:data]['FirstName']).to eq('CARLOS')
      end

      it 'ignora o mapping sem quebrar quando o payload é inválido (campo obrigatório ausente)' do
        event_invalido = Event.create!(
          project: project,
          external_id: 'evt_invalido',
          event_type: 'delivery_validated',
          payload: { driver: {} } # first_name ausente — FirstName será nil
        )

        # Não deve lançar exceção, apenas omitir o mapping inválido
        expect {
          result = MappingEngine.new(event_invalido).execute!
          # Payload inválido → mapping pulado → array vazio
          expect(result).to be_empty
        }.not_to raise_error
      end
    end
  end
end

