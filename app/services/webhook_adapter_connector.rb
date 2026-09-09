# app/services/webhook_adapter_connector.rb
#
# Adapta o WebhookDispatcher para a interface padrão do BaseConnector (deliver!/execute_delivery).
# Isso permite que o ProcessEventJob trate todos os conectores de forma uniforme,
# sem precisar de um case especial para webhook.
#
class WebhookAdapterConnector < BaseConnector
  protected

  def execute_delivery
    target_url = credentials["url"].presence || "https://api.mock-endpoint.com/webhook"

    uri  = URI.parse(target_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl      = (uri.scheme == "https")
    http.read_timeout = 5
    http.open_timeout = 5

    request = Net::HTTP::Post.new(uri.path.presence || "/")
    request["Content-Type"] = "application/json"
    request["Authorization"] = "Bearer #{credentials['token']}" if credentials["token"].present?
    data_payload = if payload.is_a?(Hash) && (payload.key?(:data) || payload.key?("data"))
                     payload[:data] || payload["data"]
                   elsif payload.is_a?(Hash)
                     payload.except(:target_object, "target_object")
                   else
                     payload
                   end

    request.body = data_payload.to_json

    response = http.request(request)

    if response.code.to_i.between?(200, 299)
      "Webhook entregue com sucesso (HTTP #{response.code}): #{target_url}"
    else
      raise StandardError, "Webhook falhou (HTTP #{response.code}): #{response.body.to_s.truncate(200)}"
    end
  end
end
