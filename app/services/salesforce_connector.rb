# app/services/salesforce_connector.rb
require "net/http"
require "uri"

# Connector responsável pela entrega de dados e autenticação no Salesforce CRM.
# Suporta OAuth 2.0 Web Flow, Refresh Token e autenticação por Username/Password (SOAP e OAuth2).
class SalesforceConnector < BaseConnector
  connector_key "salesforce"
  connector_label "Salesforce CRM"
  connector_category "crm"
  connector_description "Cria sObjects no Salesforce REST API com OAuth 2.0, Refresh Token ou SOAP Login."
  connector_auth_types %w[api_key oauth2]

  AUTH_STRATEGIES = [
    { value: "oauth_webflow", label: "OAuth 2.0 Web Flow (Connected App)" },
    { value: "refresh_token", label: "OAuth 2.0 Refresh Token (App Client)" },
    { value: "username_password", label: "Usuário & Senha (SOAP / Password Grant)" }
  ].freeze

  credential_field :auth_strategy,
                   label: "Fluxo de Autenticação",
                   type: "select",
                   required: true,
                   default: "oauth_webflow",
                   options: AUTH_STRATEGIES,
                   help: "Escolha como este conector obtém e renova tokens de sessão no Salesforce."
  credential_field :instance_url,
                   label: "Instance URL",
                   type: "url",
                   required: true,
                   placeholder: "https://seu-dominio.my.salesforce.com"
  credential_field :sobject,
                   label: "sObject de Destino",
                   type: "text",
                   default: "Lead",
                   placeholder: "Lead"
  credential_field :api_version,
                   label: "Versão da API",
                   type: "text",
                   default: "v61.0",
                   placeholder: "v61.0"
  credential_field :client_id,
                   label: "OAuth Client ID (Consumer Key)",
                   type: "text",
                   visible_when: { field: "auth_strategy", in: %w[oauth_webflow refresh_token username_password] },
                   help: "Obrigatório para OAuth2; em Usuário & Senha, deixe vazio para usar SOAP Login direto."
  credential_field :client_secret,
                   label: "OAuth Client Secret",
                   type: "password",
                   secret: true,
                   visible_when: { field: "auth_strategy", in: %w[oauth_webflow refresh_token username_password] }
  credential_field :refresh_token,
                   label: "OAuth Refresh Token",
                   type: "password",
                   secret: true,
                   required: true,
                   visible_when: { field: "auth_strategy", equals: "refresh_token" }
  credential_field :access_token,
                   label: "Access Token (Opcional)",
                   type: "password",
                   secret: true,
                   visible_when: { field: "auth_strategy", equals: "oauth_webflow" },
                   help: "Preenchido automaticamente ao autorizar via botão OAuth2."
  credential_field :username,
                   label: "Usuário Salesforce",
                   type: "text",
                   required: true,
                   visible_when: { field: "auth_strategy", equals: "username_password" }
  credential_field :password,
                   label: "Senha + Security Token",
                   type: "password",
                   secret: true,
                   required: true,
                   visible_when: { field: "auth_strategy", equals: "username_password" }

  protected

  # Executa o envio do evento para o Salesforce.
  #
  # Argumentos: nenhum
  # Retorno: [String] mensagem de sucesso com ID do sObject criado
  # Exceções/Erros: StandardError em caso de falha de autenticação ou HTTP
  def execute_delivery
    if effective_access_token.blank? && can_refresh?
      Rails.logger.info("[SalesforceConnector] Access Token ausente. Autenticando via #{auth_strategy}...")
      refresh_access_token!
    end

    send_request
  rescue StandardError => e
    if e.message.include?("HTTP 401") && can_refresh?
      Rails.logger.info("[SalesforceConnector] Token expirado (401). Renovando via #{auth_strategy}...")
      refresh_access_token!
      send_request
    else
      raise e
    end
  end

  # Valida autenticação/renovação de sessão com o Salesforce.
  #
  # @return [Hash] resultado do handshake
  def perform_connection_test
    if can_refresh?
      refresh_access_token!
      integration.reload
      {
        success: true,
        message: "Autenticação e Handshake Salesforce confirmados via servidor oficial!",
        details: {
          instance_url: effective_instance_url,
          auth_mode: auth_strategy.to_s,
          access_token_status: "Token de sessão obtido com sucesso"
        }
      }
    elsif effective_access_token.present? && effective_instance_url.present?
      {
        success: true,
        message: "Access Token Salesforce presente e pronto para uso.",
        details: {
          instance_url: effective_instance_url,
          auth_mode: credentials["auth_strategy"].presence || "oauth_webflow",
          access_token_status: "Token ativo configurado"
        }
      }
    elsif credentials["auth_strategy"] == "oauth_webflow"
      {
        success: false,
        message: "Fluxo OAuth2 Web Flow aguardando autorização. Clique no botão OAuth2 para conectar o Connected App.",
        details: { instance_url: effective_instance_url || "N/A", auth_mode: "oauth_webflow" }
      }
    else
      {
        success: false,
        message: "Credenciais do Salesforce incompletas. Informe Usuário e Senha (ou Client ID e Secret).",
        details: { instance_url: effective_instance_url || "N/A" }
      }
    end
  end

  private

  # Dispara a requisição REST para inserção do sObject (ex: Lead).
  def send_request
    instance_url = effective_instance_url
    access_token = effective_access_token
    target_obj   = (payload.is_a?(Hash) && (payload[:target_object] || payload["target_object"])).presence
    sobject      = target_obj || credentials["sobject"].presence || "Lead"
    api_version  = credentials["api_version"].presence || "v61.0"

    raise StandardError, "Salesforce Instance URL inválida ou ausente" if instance_url.blank?
    raise StandardError, "Salesforce Access Token ausente." if access_token.blank?

    uri = OutboundUrlGuard.validate!("#{instance_url.chomp('/')}/services/data/#{api_version}/sobjects/#{sobject}")

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = (uri.scheme == "https")
    http.read_timeout = 5

    data_payload = extracted_data_payload

    request = Net::HTTP::Post.new(uri.path)
    request["Content-Type"] = "application/json"
    request["Authorization"] = "Bearer #{access_token}"
    request.body = data_payload.to_json

    response = http.request(request)

    if response.code.to_i >= 200 && response.code.to_i < 300
      response_body = JSON.parse(response.body) rescue {}
      "Salesforce REST Success: #{sobject} criado com ID #{response_body['id']}"
    else
      raise StandardError, "Erro Salesforce REST (HTTP #{response.code}): #{response.body}"
    end
  end

  def effective_instance_url
    credentials["instance_url"].presence || integration.instance_url.presence
  end

  def effective_access_token
    credentials["access_token"].presence || integration.oauth_access_token.presence
  end

  def effective_refresh_token
    credentials["refresh_token"].presence || integration.oauth_refresh_token.presence
  end

  def effective_client_id
    credentials["client_id"].presence || integration.oauth_client_id.presence
  end

  def effective_client_secret
    credentials["client_secret"].presence || integration.oauth_client_secret.presence
  end

  # Identifica a estratégia de autenticação baseada na escolha explícita ou nos parâmetros armazenados.
  def auth_strategy
    explicit = credentials["auth_strategy"].to_s.strip
    case explicit
    when "refresh_token"
      :refresh_token
    when "username_password"
      :username_password
    when "oauth_webflow"
      effective_refresh_token.present? ? :refresh_token : :none
    else
      if effective_refresh_token.present?
        :refresh_token
      elsif credentials["username"].present? && credentials["password"].present?
        :username_password
      else
        :none
      end
    end
  end

  # Verifica se é possível autenticar/renovar o token.
  def can_refresh?
    return credentials["username"].present? && credentials["password"].present? if auth_strategy == :username_password

    auth_strategy != :none && effective_client_id.present? && effective_client_secret.present?
  end

  # Delega a renovação/autenticação para a estratégia adequada.
  def refresh_access_token!
    if auth_strategy == :username_password && effective_client_id.blank?
      authenticate_via_soap!
    else
      authenticate_via_oauth2!
    end
  end

  # Autenticação direta via SOAP Login (padrão simple-salesforce) quando não há Client ID/Secret.
  def authenticate_via_soap!
    auth_url = credentials["instance_url"].presence || "https://login.salesforce.com"
    auth_url = auth_url.include?("sandbox") || auth_url.include?("test") ? "https://test.salesforce.com" : auth_url
    soap_endpoint = "#{auth_url.chomp('/')}/services/Soap/u/57.0"

    xml_body = <<~XML
      <?xml version="1.0" encoding="utf-8" ?>
      <env:Envelope xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:env="http://schemas.xmlsoap.org/soap/envelope/">
        <env:Body>
          <n1:login xmlns:n1="urn:partner.soap.sforce.com">
            <n1:username>#{credentials['username']}</n1:username>
            <n1:password>#{credentials['password']}</n1:password>
          </n1:login>
        </env:Body>
      </env:Envelope>
    XML

    uri = OutboundUrlGuard.validate!(soap_endpoint)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = (uri.scheme == "https")
    http.read_timeout = 10

    request = Net::HTTP::Post.new(uri.path)
    request["Content-Type"] = "text/xml; charset=UTF-8"
    request["SOAPAction"] = "login"
    request.body = xml_body

    response = http.request(request)

    if response.code.to_i == 200
      session_id = response.body.match(%r{<sessionId>(.*?)</sessionId>})&.captures&.first
      server_url = response.body.match(%r{<serverUrl>(.*?)</serverUrl>})&.captures&.first

      raise StandardError, "Formato de resposta SOAP do Salesforce inválido." if session_id.blank?

      new_instance_url = if server_url.present?
                           uri_server = OutboundUrlGuard.validate!(server_url)
                           "#{uri_server.scheme}://#{uri_server.host}"
      else
                           auth_url
      end

      updated_credentials = credentials.merge(
        "access_token" => session_id,
        "instance_url" => new_instance_url
      )

      integration.update!(credentials: updated_credentials)
    else
      fault_msg = response.body.match(%r{<faultstring>(.*?)</faultstring>})&.captures&.first
      raise StandardError, "Falha de autenticação Salesforce SOAP: #{fault_msg || response.body}"
    end
  end

  # Autenticação via OAuth2 token endpoint (Refresh Token ou Username/Password com Client ID).
  def authenticate_via_oauth2!
    auth_url = effective_instance_url.to_s.include?("sandbox") ? "https://test.salesforce.com" : "https://login.salesforce.com"
    uri = OutboundUrlGuard.validate!("#{auth_url}/services/oauth2/token")

    payload_params = {
      "client_id"     => effective_client_id,
      "client_secret" => effective_client_secret
    }

    case auth_strategy
    when :refresh_token
      payload_params["grant_type"]    = "refresh_token"
      payload_params["refresh_token"] = effective_refresh_token
    when :username_password
      payload_params["grant_type"]    = "password"
      payload_params["username"]      = credentials["username"]
      payload_params["password"]      = credentials["password"]
    end

    response = Net::HTTP.post_form(uri, payload_params)

    if response.code.to_i == 200
      tokens = JSON.parse(response.body)
      updated_credentials = credentials.merge("access_token" => tokens["access_token"])
      integration.update!(credentials: updated_credentials)
    else
      raise StandardError, "Falha de autenticação Salesforce OAuth2 [#{auth_strategy}]: #{response.body}"
    end
  end
end
