# spec/services/data_transformer_spec.rb
require 'rails_helper'

RSpec.describe DataTransformer, type: :service do
  describe '.apply' do
    context 'Transformações de String' do
      it 'converte textos para UPPERCASE corretamente' do
        expect(described_class.apply('jose pereira', 'uppercase')).to eq('JOSE PEREIRA')
      end

      it 'converte textos para lowercase corretamente' do
        expect(described_class.apply('APLICACAO_SaaS', 'lowercase')).to eq('aplicacao_saas')
      end

      it 'trunca strings longas respeitando o limite passado por opção' do
        texto = 'Plataforma Agnóstica de Ingestão de Dados'
        expect(described_class.apply(texto, 'truncate', limit: 15)).to eq('Plataforma A...')
      end
    end

    context 'Transformações de Tipo e Números' do
      it 'faz o casting seguro de valores para inteiros (integer)' do
        expect(described_class.apply('123', 'integer')).to eq(123)
        expect(described_class.apply(45.99, 'to_i')).to eq(45)
      end
    end

    context 'Formatação de Datas (format_date)' do
      it 'formata uma string de data ISO-8601 para um padrão customizado' do
        data_bruta = '2026-07-07T14:30:00Z'
        # Formato europeu/brasileiro padrão: Dia/Mês/Ano
        resultado = described_class.apply(data_bruta, 'format_date', format: '%d/%m/%Y')
        expect(resultado).to eq('07/07/2026')
      end

      it 'consegue extrair apenas o ano e hora se configurado nas opções' do
        data_bruta = '2026-12-25'
        resultado = described_class.apply(data_bruta, 'format_date', format: '%Y')
        expect(resultado).to eq('2026')
      end
    end

    context 'Blindagem e Tratamento de Erros' do
      it 'retorna nil imediatamente se o valor de entrada for nil' do
        expect(described_class.apply(nil, 'uppercase')).to be_nil
      end

      it 'devolve o valor original intacto se tentar aplicar uma data num texto inválido' do
        expect(described_class.apply('texto_aleatorio', 'format_date', format: '%d/%m/%Y')).to eq('texto_aleatorio')
      end

      it 'devolve o valor original se o tipo de transformação for desconhecido' do
        expect(described_class.apply('Manter Igual', 'invalid_helper')).to eq('Manter Igual')
      end
    end
  end
end
