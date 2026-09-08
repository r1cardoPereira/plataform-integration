# spec/services/salesforce_connector_spec.rb
require 'rails_helper'
require 'net/http'

RSpec.describe SalesforceConnector, type: :service do
  let(:customer) { Customer.create!(name: 'Logística Avançada', slug: 'log-adv') }
  let(:project)  { Project.create!(name: 'Sincronizador CRM', customer: customer) }
  let(:event)    { Event.create!(project: project, external_id: 'evt_sf_123', event_type: 'lead_captured', payload: { 'status' => 'active' }) }
  let(:job_log)  { event.jobs.create!(status: 'pending') }

  # Payload transformado que o conector enviará para o sObject do Salesforce
  let(:transformed_payload) { { 'FirstName' => 'José', 'LastName' => 'Pereira', 'Company' => 'Hub Enterprise' } }

  describe '#deliver!' do
    # ==========================================================================
    # 🟢 CENÁRIO 1: CAMINHO FELIZ (TOKEN JÁ ATIVO)
    # ==========================================================================
    context 'quando o token atual já está válido (Caminho Feliz)' do
      let(:integration) do
        Integration.create!(
          project: project,
          name: 'Salesforce Active Token',
          system_type: 'salesforce',
          encrypted_credentials: {
            'instance_url' => 'https://na99.salesforce.com',
            'access_token' => 'token_valido_atual',
            'sobject'      => 'Lead'
          }
        )
      end

      it 'injeta os dados com sucesso e regista o ID gerado pelo Salesforce' do
        mock_response = Net::HTTPCreated.new('1.1', '201', 'Created')
        allow(mock_response).to receive(:body).and_return({ 'id' => '00Q8000000xYz123', 'success' => true }.to_json)
        allow_any_instance_of(Net::HTTP).to receive(:request).and_return(mock_response)

        connector = described_class.new(integration, transformed_payload, job_log)
        result = connector.deliver!

        expect(result).to be true
        expect(job_log.reload.status).to eq('success')
        expect(job_log.error_message).to include('Salesforce REST Success: Lead criado com ID 00Q8000000xYz123')
      end
    end

    # ==========================================================================
    # 🔄 CENÁRIO 2: ESTEIRA REFRESH TOKEN (APP CLIENT)
    # ==========================================================================
    context 'com Estratégia de Refresh Token (App Client Scope)' do
      let(:refresh_integration) do
        Integration.create!(
          project: project,
          name: 'Salesforce App Client',
          system_type: 'salesforce',
          encrypted_credentials: {
            'instance_url'  => 'https://na99.salesforce.com',
            'client_id'     => 'client_id_apps',
            'client_secret' => 'client_secret_apps',
            'refresh_token' => 'refresh_token_eterno_123',
            'access_token'  => 'token_expirado_antigo'
          }
        )
      end

      it 'renova o access_token via grant_type=refresh_token após receber 401 e realiza o reenvio com sucesso' do
        connector = described_class.new(refresh_integration, transformed_payload, job_log)

        mock_401 = Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized')
        allow(mock_401).to receive(:body).and_return('Session expired or invalid')

        mock_oauth_200 = Net::HTTPOK.new('1.1', '200', 'OK')
        allow(mock_oauth_200).to receive(:body).and_return({ 'access_token' => 'novo_token_via_refresh' }.to_json)

        mock_created_201 = Net::HTTPCreated.new('1.1', '201', 'Created')
        allow(mock_created_201).to receive(:body).and_return({ 'id' => '00Q800_REFRESHED', 'success' => true }.to_json)

        # 🛠️ CORREÇÃO CIRÚRGICA: Consumo linear de respostas através de um array shift compartilhado
        responses = [ mock_401, mock_created_201 ]
        allow_any_instance_of(Net::HTTP).to receive(:request) { responses.shift }
        allow(Net::HTTP).to receive(:post_form).and_return(mock_oauth_200)

        result = connector.deliver!

        expect(result).to be true
        expect(refresh_integration.reload.encrypted_credentials['access_token']).to eq('novo_token_via_refresh')
        expect(job_log.reload.status).to eq('success')
        expect(job_log.error_message).to include('00Q800_REFRESHED')
      end
    end

    # ==========================================================================
    # 🔑 CENÁRIO 3: ESTEIRA AUTENTICAÇÃO NOMINAL (USER + SENHA + TOKEN)
    # ==========================================================================
    context 'com Estratégia de Autenticação Nominal (Username-Password)' do
      let(:nominal_integration) do
        Integration.create!(
          project: project,
          name: 'Salesforce User Scope',
          system_type: 'salesforce',
          encrypted_credentials: {
            'instance_url'  => 'https://na99.salesforce.com',
            'client_id'     => 'client_id_123',
            'client_secret' => 'client_secret_456',
            'username'      => 'admin@hub.com',
            'password'      => 'senha_secreta_token_789',
            'access_token'  => 'token_expirado_antigo'
          }
        )
      end

      it 'renova o token via grant_type=password após receber 401 e realiza o reenvio com sucesso' do
        connector = described_class.new(nominal_integration, transformed_payload, job_log)

        mock_401 = Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized')
        allow(mock_401).to receive(:body).and_return('Session expired or invalid')

        mock_oauth_200 = Net::HTTPOK.new('1.1', '200', 'OK')
        allow(mock_oauth_200).to receive(:body).and_return({ 'access_token' => 'novo_token_nominal_gerado' }.to_json)

        mock_created_201 = Net::HTTPCreated.new('1.1', '201', 'Created')
        allow(mock_created_201).to receive(:body).and_return({ 'id' => '00Q800_NOMINAL', 'success' => true }.to_json)

        # 🛠️ CORREÇÃO CIRÚRGICA: Consumo linear de respostas para o fluxo nominal
        responses = [ mock_401, mock_created_201 ]
        allow_any_instance_of(Net::HTTP).to receive(:request) { responses.shift }
        allow(Net::HTTP).to receive(:post_form).and_return(mock_oauth_200)

        result = connector.deliver!

        expect(result).to be true
        expect(nominal_integration.reload.encrypted_credentials['access_token']).to eq('novo_token_nominal_gerado')
        expect(job_log.reload.status).to eq('success')
      end
    end

    # ==========================================================================
    # ⚡ CENÁRIO 3B: AUTENTICAÇÃO SOAP DIRETA (USER + SENHA SEM CLIENT ID/SECRET)
    # ==========================================================================
    context 'com Autenticação SOAP direta (Username + Password sem Client ID)' do
      let(:soap_integration) do
        Integration.create!(
          project: project,
          name: 'Salesforce SOAP Direct',
          system_type: 'salesforce',
          encrypted_credentials: {
            'instance_url' => 'https://login.salesforce.com',
            'username'     => 'admin@hub.com',
            'password'     => 'senha123token456'
          }
        )
      end

      it 'autentica via SOAP no primeiro envio e obtém o sessionId' do
        connector = described_class.new(soap_integration, transformed_payload, job_log)

        soap_xml_response = Net::HTTPOK.new('1.1', '200', 'OK')
        allow(soap_xml_response).to receive(:body).and_return(
          '<loginResponse><result><sessionId>session_id_soap_123</sessionId><serverUrl>https://na100.salesforce.com/services/Soap/u/57.0</serverUrl></result></loginResponse>'
        )

        mock_created_201 = Net::HTTPCreated.new('1.1', '201', 'Created')
        allow(mock_created_201).to receive(:body).and_return({ 'id' => '00Q800_SOAP', 'success' => true }.to_json)

        responses = [ soap_xml_response, mock_created_201 ]
        allow_any_instance_of(Net::HTTP).to receive(:request) { responses.shift }

        result = connector.deliver!

        expect(result).to be true
        expect(soap_integration.reload.credentials['access_token']).to eq('session_id_soap_123')
        expect(soap_integration.credentials['instance_url']).to eq('https://na100.salesforce.com')
        expect(job_log.reload.status).to eq('success')
      end
    end

    # ==========================================================================
    # 🛑 CENÁRIO 4: FALHAS DE CONTRATO/REGRAS DE NEGÓCIO DO DESTINO
    # ==========================================================================
    context 'quando ocorrem falhas de validação de dados da API do Salesforce' do
      let(:integration) do
        Integration.create!(
          project: project,
          name: 'Salesforce Active Token',
          system_type: 'salesforce',
          encrypted_credentials: {
            'instance_url' => 'https://na99.salesforce.com',
            'access_token' => 'token_valido_atual',
            'sobject'      => 'Lead'
          }
        )
      end

      it 'captura o erro HTTP 400 da Salesforce e salva o log de auditoria como failed' do
        mock_bad_request = Net::HTTPBadRequest.new('1.1', '400', 'Bad Request')
        allow(mock_bad_request).to receive(:body).and_return([ { 'message' => 'Required fields are missing: [LastName]', 'errorCode' => 'REQUIRED_FIELD_MISSING' } ].to_json)
        allow_any_instance_of(Net::HTTP).to receive(:request).and_return(mock_bad_request)

        connector = described_class.new(integration, transformed_payload, job_log)
        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq('failed')
        expect(job_log.error_message).to include('Erro Salesforce REST (HTTP 400)')
        expect(job_log.error_message).to include('REQUIRED_FIELD_MISSING')
      end
    end

    # ==========================================================================
    # 🛡️ CENÁRIO 5: BLINDAGEM LOCAL DE CREDENCIAIS INCOMPLETAS
    # ==========================================================================
    context 'quando as credenciais locais estão totalmente em falta' do
      let(:incomplete_integration) do
        Integration.create!(
          project: project,
          name: 'Salesforce Incomplete',
          system_type: 'salesforce',
          encrypted_credentials: {
            'instance_url' => 'https://na99.salesforce.com'
          }
        )
      end

      it 'aborta a transmissão localmente de forma segura e não dispara chamadas de rede' do
        connector = described_class.new(incomplete_integration, transformed_payload, job_log)

        expect_any_instance_of(Net::HTTP).not_to receive(:request)

        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq('failed')
        expect(job_log.error_message).to include('Salesforce Access Token ausente')
      end
    end
  end
end
