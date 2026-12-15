# app/services/webhook_adapter_connector.rb
require "net/http"
require "openssl"
require "uri"

# Conector HTTP genérico com suporte a POST/PUT/PATCH, Bearer Token,
# assinatura HMAC-SHA256 (`X-Hub-Signature-256`) e headers customizados.
class WebhookAdapterConnector < BaseConnector
  DEFAULT_FALLBACK_URL = "https://api.mock-endpoint.com/webhook".freeze
  ALLOWED_METHODS = %w[POST PUT PATCH].freeze

  connector_key "webhook"
  connector_label "HTTP Webhook"
  connector_category "generic"
  connector_description "Entrega payloads JSON via HTTP (POST/PUT/PATCH) com Bearer Token, headers customizados e assinatura HMAC-SHA256."
  connector_auth_types [ "api_key" ]

  credential_field :url,
                   label: "URL de Destino",
                   type: "url",
                   required: true,
                   placeholder: "https://api.destino.com/webhooks/events"
  credential_field :http_method,
                   label: "Método HTTP",
                   type: "select",
                   default: "POST",
                   options: ALLOWED_METHODS
  credential_field :token,
                   label: "Bearer Token (Opcional)",
                   type: "password",
                   secret: true,
                   placeholder: "tok_live_..."
  credential_field :signing_secret,
                   label: "Signing Secret HMAC-SHA256 (Opcional)",
                   type: "password",
                   secret: true,
                   help: "Quando informado, envia o header X-Hub-Signature-256: sha256=..."
  credential_field :custom_headers,
                   label: "Headers Customizados (JSON opcional)",
                   type: "json",
                   placeholder: '{"X-Source": "platform-integration"}'

  protected

  # Dispara a requisição HTTP configurada para o endpoint do webhook.
  #
  # @return [String] mensagem de confirmação com HTTP status e URL
  # @raise [StandardError] se o método HTTP for inválido ou a resposta não for 2xx
  def execute_delivery
    target_url = credentials["url"].presence || DEFAULT_FALLBACK_URL
    uri = OutboundUrlGuard.validate!(target_url)

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl      = (uri.scheme == "https")
    http.read_timeout = 5
    http.open_timeout = 5

    request = build_http_request(uri)
    request["Content-Type"] = "application/json"
    request["Authorization"] = "Bearer #{credentials['token']}" if credentials["token"].present?
    apply_custom_headers(request)

    body_json = extracted_data_payload.to_json
    request.body = body_json

    if credentials["signing_secret"].present?
      signature = OpenSSL::HMAC.hexdigest("SHA256", credentials["signing_secret"].to_s, body_json)
      request["X-Hub-Signature-256"] = "sha256=#{signature}"
    end

    response = http.request(request)

    if response.code.to_i.between?(200, 299)
      "Webhook entregue com sucesso (HTTP #{response.code}): #{target_url}"
    else
      raise StandardError, "Webhook falhou (HTTP #{response.code}): #{response.body.to_s.truncate(200)}"
    end
  end

  # Executa um GET leve no endpoint configurado para validar conectividade.
  #
  # @return [Hash] resultado do handshake com status HTTP
  def perform_connection_test
    target_url = credentials["url"].presence || credentials["instance_url"].presence
    if target_url.blank?
      return {
        success: false,
        message: "URL do Webhook não configurada.",
        details: {}
      }
    end

    uri = OutboundUrlGuard.validate!(target_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = (uri.scheme == "https")
    http.open_timeout = 5
    http.read_timeout = 5

    req = Net::HTTP::Get.new(uri.request_uri)
    req["Authorization"] = "Bearer #{credentials['token']}" if credentials["token"].present?
    apply_custom_headers(req)

    resp = http.request(req)
    {
      success: resp.code.to_i < 500,
      message: "Endpoint Webhook respondeu com HTTP #{resp.code}",
      details: { target_url: target_url, http_code: resp.code }
    }
  end

  private

  def build_http_request(uri)
    method = credentials["http_method"].to_s.upcase.presence || "POST"
    request_path = uri.request_uri.presence || "/"

    case method
    when "POST"  then Net::HTTP::Post.new(request_path)
    when "PUT"   then Net::HTTP::Put.new(request_path)
    when "PATCH" then Net::HTTP::Patch.new(request_path)
    else
      raise StandardError, "Método HTTP não suportado para webhook: '#{method}'"
    end
  end

  def apply_custom_headers(request)
    raw_headers = credentials["custom_headers"]
    return if raw_headers.blank?

    parsed = raw_headers.is_a?(Hash) ? raw_headers : JSON.parse(raw_headers.to_s)
    return unless parsed.is_a?(Hash)

    parsed.each do |header_name, header_value|
      next if header_name.to_s.strip.empty?

      request[header_name.to_s] = header_value.to_s
    end
  rescue JSON::ParserError => e
    raise StandardError, "Headers customizados inválidos (JSON malformado): #{e.message}"
  end
end
