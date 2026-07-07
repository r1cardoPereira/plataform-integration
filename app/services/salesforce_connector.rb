# app/services/salesforce_connector.rb
require "net/http"
require "uri"

class SalesforceConnector < BaseConnector
  protected

  def execute_delivery
    # Tentativa 1: Dispara com o access_token atual do banco
    send_request
  rescue StandardError => e
    # Se der 401 (Não autorizado), tenta rodar a esteira de refresh baseada na estratégia
    if e.message.include?("HTTP 401") && can_refresh?
      Rails.logger.info("[SalesforceConnector] Token expirado (401). Iniciando renovação via estratégia: #{auth_strategy}...")

      refresh_access_token!

      # Retenta o envio com o novo token salvo
      send_request
    else
      raise e
    end
  end

  private

  # Executa a requisição REST de inserção do sObject
  def send_request
    instance_url = credentials["instance_url"]
    access_token = credentials["access_token"]
    sobject      = credentials["sobject"] || "Lead"
    api_version  = credentials["api_version"] || "v61.0"

    raise StandardError, "Salesforce Instance URL inválida ou ausente" if instance_url.blank?
    raise StandardError, "Salesforce Access Token ausente. Aguardando primeira autenticação." if access_token.blank?

    uri = URI.parse("#{instance_url.chomp('/')}/services/data/#{api_version}/sobjects/#{sobject}")

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = (uri.scheme == "https")
    http.read_timeout = 5

    request = Net::HTTP::Post.new(uri.path)
    request["Content-Type"] = "application/json"
    request["Authorization"] = "Bearer #{access_token}"
    request.body = payload.to_json

    response = http.request(request)

    if response.code.to_i >= 200 && response.code.to_i < 300
      response_body = JSON.parse(response.body) rescue {}
      "Salesforce REST Success: #{sobject} criado com ID #{response_body['id']}"
    else
      raise StandardError, "Erro Salesforce REST (HTTP #{response.code}): #{response.body}"
    end
  end

  # Deteta dinamicamente qual o método de autenticação disponível
  def auth_strategy
    if credentials["refresh_token"].present?
      :refresh_token
    elsif credentials["username"].present? && credentials["password"].present?
      :username_password
    else
      :none
    end
  end

  def can_refresh?
    auth_strategy != :none && credentials["client_id"].present? && credentials["client_secret"].present?
  end

  # Concentra o motor de renovação de credenciais
  def refresh_access_token!
    auth_url = credentials["instance_url"].include?("sandbox") ? "https://test.salesforce.com" : "https://login.salesforce.com"
    uri = URI.parse("#{auth_url}/services/oauth2/token")

    # Monta os parâmetros base exigidos em ambos os fluxos OAuth2
    payload_params = {
      "client_id"     => credentials["client_id"],
      "client_secret" => credentials["client_secret"]
    }

    # Injeta os parâmetros específicos baseado na estratégia detetada
    case auth_strategy
    when :refresh_token
      payload_params["grant_type"]    = "refresh_token"
      payload_params["refresh_token"] = credentials["refresh_token"]
    when :username_password
      payload_params["grant_type"]    = "password"
      payload_params["username"]      = credentials["username"]

      # Nota técnica: Se o utilizador estiver fora do IP confiável da Salesforce,
      # o campo 'password' deve ser a concatenação da Senha + Token de Segurança (ex: "MinhaSenha123AbCdEfGhIj")
      payload_params["password"]      = credentials["password"]
    end

    response = Net::HTTP.post_form(uri, payload_params)

    if response.code.to_i == 200
      tokens = JSON.parse(response.body)

      # Mescla o novo access_token gerado de volta no hash encriptado
      updated_credentials = credentials.merge("access_token" => tokens["access_token"])

      # Salva fisicamente no banco de dados através da Engine do Rails
      integration.update!(encrypted_credentials: updated_credentials)
    else
      raise StandardError, "Falha crítica de autenticação Salesforce OAuth2 [#{auth_strategy}]: #{response.body}"
    end
  end
end
