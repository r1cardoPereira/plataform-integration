# spec/models/event_spec.rb
require 'rails_helper'

RSpec.describe Event, type: :model do
  let(:customer) { Customer.create!(name: 'Empresa Teste', slug: 'empresa-teste') }
  let(:project) { Project.create!(name: 'Projeto Ingestão', customer: customer) }

  describe 'associações' do
    it 'tem muitos event_files' do
      association = described_class.reflect_on_association(:event_files)
      expect(association.macro).to eq(:has_many)
      expect(association.options[:dependent]).to eq(:destroy)
    end

    it 'tem muitos jobs' do
      association = described_class.reflect_on_association(:jobs)
      expect(association.macro).to eq(:has_many)
      expect(association.options[:dependent]).to eq(:destroy)
    end
  end
end
