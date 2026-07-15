# spec/requests/api/v1/rate_limiting_spec.rb
require 'rails_helper'

RSpec.describe 'Rate Limiting (Rack::Attack)', type: :request do
  before(:each) do
    # Habilita o Rack::Attack apenas para estes testes
    Rack::Attack.enabled = true
    # Usa um memory store temporário nos testes porque o padrão do Rails env test é :null_store
    @original_store = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
  end

  after(:each) do
    # Restaura o store original e desabilita o rack-attack
    Rack::Attack.cache.store = @original_store
    Rack::Attack.enabled = false
  end

  describe 'Geral /api/ (100 req/min por IP)' do
    it 'bloqueia a requisição após exceder o limite geral' do
      # Mockamos um IP externo para não cair na safelist local
      ip_externo = '203.0.113.195'

      # Fazemos 100 requisições aceitáveis
      100.times do
        get '/api/v1/projects', headers: { 'REMOTE_ADDR' => ip_externo }
      end

      # A requisição 101 deve ser bloqueada com status 429
      get '/api/v1/projects', headers: { 'REMOTE_ADDR' => ip_externo }

      expect(response).to have_http_status(:too_many_requests)
      body = JSON.parse(response.body)
      expect(body['error']).to eq('Limite de requisições excedido')
      expect(response.headers['Retry-After']).to be_present
    end
  end

  describe 'Autenticação /auth/login (5 req/min por IP)' do
    let(:customer) { Customer.create!(name: 'Rate Limit Org', slug: 'rate-limit-org') }
    let!(:user) { User.create!(email: 'rate@limit.com', password: 'password123', customer: customer) }

    it 'bloqueia após a quinta tentativa consecutiva' do
      ip_externo = '203.0.113.196'
      login_params = { user: { email: 'rate@limit.com', password: 'password123' } }

      # 5 tentativas permitidas
      5.times do
        post '/api/v1/auth/login', params: login_params, headers: { 'REMOTE_ADDR' => ip_externo }
      end

      # A 6ª tentativa consecutiva é bloqueada
      post '/api/v1/auth/login', params: login_params, headers: { 'REMOTE_ADDR' => ip_externo }

      expect(response).to have_http_status(:too_many_requests)
      body = JSON.parse(response.body)
      expect(body['error']).to eq('Limite de requisições excedido')
    end
  end

  describe 'Safelist (Localhost)' do
    it 'não bloqueia requisições vindas de localhost (127.0.0.1)' do
      # 105 requisições de localhost (excedendo o limite geral)
      105.times do
        get '/api/v1/projects', headers: { 'REMOTE_ADDR' => '127.0.0.1' }
      end

      # Não deve retornar 429 (retorna 401 Unauthorized porque falta JWT, mas não 429)
      expect(response).not_to have_http_status(:too_many_requests)
    end
  end
end
