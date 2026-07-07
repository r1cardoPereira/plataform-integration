# spec/services/sap_connector_spec.rb
require 'rails_helper'
require 'net/http'

RSpec.describe SapConnector, type: :service do
  let(:customer) { Customer.create!(name: 'Indústrias Metalúrgicas', slug: 'ind-metal') }
  let(:project)  { Project.create!(name: 'SAP Sync Engine', customer: customer) }
  let(:event)    { Event.create!(project: project, external_id: 'evt_sap_001', event_type: 'material_created', payload: { 'id' => 'mat_99' }) }
  let(:job_log)  { event.jobs.create!(status: 'pending') }
  let(:transformed_payload) { { 'MaterialId' => 'MAT-99', 'Quantity' => 150 } }

  describe '#deliver!' do
    # ==========================================================================
    # TESTS: ESTRATÉGIA ODATA
    # ==========================================================================
    context 'quando configurado para usar a estratégia OData' do
      let(:odata_integration) do
        Integration.create!(
          project: project,
          name: 'SAP ERP Gateway',
          system_type: 'sap',
          encrypted_credentials: {
            'connection_type'  => 'odata',
            'base_url'         => 'https://sap-server.com/sap/opu/odata/sap',
            'service_endpoint' => 'ZINGEST_SRV/MaterialSet',
            'username'         => 'sap_user',
            'password'         => 'sap_password'
          }
        )
      end

      it 'realiza o handshake para buscar o CSRF Token e os Cookies e depois injeta os dados com sucesso' do
        connector = described_class.new(odata_integration, transformed_payload, job_log)

        # 1. Simula a resposta do handshake GET (Retorna o token no Header e os cookies)
        mock_get_response = Net::HTTPOK.new('1.1', '200', 'OK')
        mock_get_response['x-csrf-token'] = 'SAP-CSRF-TOKEN-SECURE-12345'
        mock_get_response['set-cookie'] = 'SAP_SESSIONID_123=abc; path=/'
        allow(mock_get_response).to receive(:body).and_return('')

        # 2. Simula a resposta do disparo POST real (201 Created)
        mock_post_response = Net::HTTPCreated.new('1.1', '201', 'Created')
        allow(mock_post_response).to receive(:body).and_return({ 'd' => { 'Success' => true } }.to_json)

        # Injeta as respostas sequenciais na esteira HTTP
        responses = [ mock_get_response, mock_post_response ]
        allow_any_instance_of(Net::HTTP).to receive(:request) { responses.shift }

        result = connector.deliver!

        expect(result).to be true
        expect(job_log.reload.status).to eq('success')
        expect(job_log.error_message).to include('SAP OData Success (HTTP 201)')
      end

      it 'marca o Job como falhado se o handshake do CSRF Token falhar (ex: erro de autenticação)' do
        connector = described_class.new(odata_integration, transformed_payload, job_log)

        mock_401_response = Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized')
        allow(mock_401_response).to receive(:body).and_return('Authentication Failed')
        allow_any_instance_of(Net::HTTP).to receive(:request).and_return(mock_401_response)

        result = connector.deliver!

        expect(result).to be false
        expect(job_log.reload.status).to eq('failed')
        expect(job_log.error_message).to include('Falha de Handshake SAP: Não foi possível obter X-CSRF-Token')
      end
    end

    # ==========================================================================
    # TESTS: ESTRATÉGIA RFC
    # ==========================================================================
    context 'quando configurado para usar a estratégia RFC' do
      let(:rfc_integration) do
        Integration.create!(
          project: project,
          name: 'SAP RFC Direct',
          system_type: 'sap',
          encrypted_credentials: {
            'connection_type' => 'rfc',
            'function_module' => 'Z_RFC_INGEST_EVENT'
          }
        )
      end

      it 'chaveia para a execução de RFC e processa com sucesso a estrutura parametrizada' do
        connector = described_class.new(rfc_integration, transformed_payload, job_log)

        # Garante que nenhuma chamada HTTP de rede é realizada nesta estratégia
        expect_any_instance_of(Net::HTTP).not_to receive(:request)

        result = connector.deliver!

        expect(result).to be true
        expect(job_log.reload.status).to eq('success')
        expect(job_log.error_message).to include('SAP RFC Mock Success: Estrutura Z_RFC_INGEST_EVENT validada')
      end
    end
  end
end
