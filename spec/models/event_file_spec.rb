# spec/models/event_file_spec.rb
require 'rails_helper'

RSpec.describe EventFile, type: :model do
  let(:customer) { Customer.create!(name: 'Empresa Teste', slug: 'empresa-teste') }
  let(:project) { Project.create!(name: 'Projeto Ingestão', customer: customer) }
  let(:event) do
    Event.create!(
      project: project,
      external_id: 'evt_file_test_123',
      event_type: 'delivery_completed',
      payload: { order_id: 1 }
    )
  end

  describe 'validações' do
    it 'é válido com atributos corretos' do
      event_file = EventFile.new(
        event: event,
        file_name: 'invoice.pdf',
        storage_key: 'uploads/invoice.pdf'
      )
      expect(event_file).to be_valid
    end

    it 'é inválido sem nome do arquivo' do
      event_file = EventFile.new(
        event: event,
        storage_key: 'uploads/invoice.pdf'
      )
      expect(event_file).not_to be_valid
      expect(event_file.errors[:file_name]).to include("can't be blank")
    end

    it 'é inválido sem storage key' do
      event_file = EventFile.new(
        event: event,
        file_name: 'invoice.pdf'
      )
      expect(event_file).not_to be_valid
      expect(event_file.errors[:storage_key]).to include("can't be blank")
    end
  end

  describe 'associações' do
    it 'pertence a um evento' do
      association = described_class.reflect_on_association(:event)
      expect(association.macro).to eq(:belongs_to)
    end
  end
end
