# app/services/webhook_dispatcher.rb
require "net/http"
require "uri"

class WebhookDispatcher
  def initialize(mapping_id, transformed_payload)
    @mapping = Mapping.find(mapping_id)
    @integration = @mapping.integration
    @payload = transformed_payload
  end

  def dispatch!
    # 1. Recupera o endpoint alvo das credenciais/configurações da integração
    # Se o cliente não configurou uma URL, assumimos uma URL mock para evitar crash
    target_url = @integration.encrypted_credentials["url"] || "https://api.mock-endpoint.com/webhook"

    # 2. Cria uma nova tentativa de Job associada a este processamento
    job_log = @mapping.integration.project.events
                      .find_by(event_type: @mapping.event_type) # Encontra o evento pai
                      .jobs.create!(status: "running")

    uri = URI.parse(target_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = (uri.scheme == "https")

    # Define timeouts curtos (boas práticas para não travar a fila do Solid Queue)
    http.read_timeout = 5
    http.open_timeout = 5

    request = Net::HTTP::Post.new(uri.path.blank? ? "/" : uri.path)
    request["Content-Type"] = "application/json"

    # Injeta tokens de autenticação da integração caso existam
    if @integration.encrypted_credentials["token"].present?
      request["Authorization"] = "Bearer #{@integration.encrypted_credentials['token']}"
    end

    request.body = @payload.to_json

    # 3. Executa o disparo HTTP real com tratamento de erros de rede estrito
    response = http.request(request)

    if response.code.to_i >= 200 && response.code.to_i < 300
      job_log.update!(status: "success", error_message: "HTTP #{response.code}: Entregue.")
      true
    else
      job_log.update!(status: "failed", error_message: "HTTP #{response.code}: #{response.body.to_s.truncate(200)}")
      false
    end

  rescue StandardError => e
    # Captura quedas de conexão, DNS inválido, timeouts, etc.
    job_log.update!(status: "failed", error_message: "Falha de Rede: #{e.message}")
    false
  end
end
