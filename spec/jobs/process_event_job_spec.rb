# spec/jobs/process_event_job_spec.rb
require 'rails_helper'

RSpec.describe ProcessEventJob, type: :job do
  let(:customer) { Customer.create!(name: 'Empresa Teste', slug: 'empresa-teste') }
  let(:project) { Project.create!(name: 'Projeto Ingestão', customer: customer) }

  # Cria um evento que nasce nativamente com o status padrão 'PENDING'
  let(:event) do
    Event.create!(
      project: project,
      external_id: 'evt_job_test_123',
      event_type: 'delivery_completed',
      payload: { order_id: 50 }
    )
  end

  describe '#perform' do
    it 'garante que o evento inicia como PENDING e muda para SUCCESS após a execução' do
      # Validação do estado inicial exigido na PIPE-004
      expect(event.status).to eq('PENDING')

      # Executa o job de forma síncrona apenas para avaliar o processamento interno
      ProcessEventJob.perform_now(event.id)

      # Valida se o motor alterou o estado final com sucesso
      expect(event.reload.status).to eq('SUCCESS')
    end
  end
end
