# spec/requests/api/v1/auth/sessions_spec.rb
require 'swagger_helper'

RSpec.describe 'API de Autenticação (Portal Admin)', type: :request do
  path '/api/v1/auth/login' do
    post 'Efetua login do usuário e emite o Token JWT' do
      tags 'Autenticação do Portal'
      consumes 'application/json'
      produces 'application/json'

      parameter name: :credentials, in: :body, schema: {
        type: :object,
        properties: {
          user: {
            type: :object,
            properties: {
              email: { type: :string, example: 'admin@empresa.com' },
              password: { type: :string, example: 'password123' }
            },
            required: %w[email password]
          }
        },
        required: %w[user]
      }

      response '200', 'Login efetuado com sucesso (Token enviado no Header)' do
        header 'Authorization', type: :string, description: 'Bearer token enviado pelo Rails'

        schema type: :object, properties: {
          message: { type: :string },
          user: { type: :object }
        }

        let(:customer) { Customer.create!(name: 'Empresa Teste', slug: 'empresa-teste') }

        # CORREÇÃO: Passamos o Hash puro. O Rswag cuida da conversão para JSON internamente
        let(:credentials) { { user: { email: 'admin@empresa.com', password: 'password123' } } }

        before do
          User.create!(email: 'admin@empresa.com', password: 'password123', password_confirmation: 'password123', customer: customer)
        end

        run_test!
      end

      response '401', 'Credenciais inválidas ou não autorizadas' do
        let(:credentials) { { user: { email: 'usuario_errado@empresa.com', password: '123' } } }
        run_test!
      end
    end
  end

  path '/api/v1/auth/logout' do
    delete 'Efetua logout e invalida o Token JWT no sistema' do
      tags 'Autenticação do Portal'

      # Declaramos explicitamente o cabeçalho HTTP esperado para evitar conflitos de escopo
      parameter name: :Authorization, in: :header, type: :string, description: 'Bearer TOKEN_JWT'

      response '200', 'Logout concluído com sucesso e token revogado' do
        schema type: :object, properties: {
          message: { type: :string }
        }

        let(:customer) { Customer.create!(name: 'Empresa Teste', slug: 'empresa-teste') }
        let(:user) { User.create!(email: 'logout@empresa.com', password: 'password123', customer: customer) }

        # Gera o token assinado real em tempo de execução para o teste
        let(:Authorization) { "Bearer #{Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first}" }

        run_test!
      end
    end
  end
end
