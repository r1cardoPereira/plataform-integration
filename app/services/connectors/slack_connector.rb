# app/services/connectors/slack_connector.rb
require "net/http"
require "uri"

module Connectors
  # Conector oficial para envio de notificações estruturadas (Block Kit)
  # em canais do Slack via Incoming Webhooks.
  class SlackConnector < BaseConnector
    MAX_FIELDS = 10

    connector_key "slack"
    connector_label "Slack"
    connector_category "messaging"
    connector_description "Envia alertas estruturados em Block Kit para canais Slack via Incoming Webhook."
    connector_auth_types [ "api_key" ]

    credential_field :webhook_url,
                     label: "Incoming Webhook URL",
                     type: "url",
                     required: true,
                     secret: true,
                     placeholder: "https://hooks.slack.com/services/T000/B000/XXXX"
    credential_field :channel_label,
                     label: "Canal de Referência (Opcional)",
                     type: "text",
                     placeholder: "#ops-alerts",
                     help: "Apenas informativo para logs e auditoria"
    credential_field :title_prefix,
                     label: "Prefixo do Título (Opcional)",
                     type: "text",
                     default: "Hub Event",
                     placeholder: "Order Paid"

    protected

    # Formata o payload transformado em Block Kit e dispara para o Incoming Webhook do Slack.
    #
    # @return [String] mensagem de confirmação da entrega
    # @raise [StandardError] se `webhook_url` estiver ausente ou o Slack responder erro HTTP
    def execute_delivery
      webhook_url = validated_webhook_url!
      channel_label = credentials["channel_label"].to_s.strip

      response = post_slack_message(webhook_url, build_block_kit_payload)

      if response.code.to_i.between?(200, 299)
        suffix = channel_label.present? ? " em #{channel_label}" : ""
        "Slack notificação entregue (HTTP #{response.code})#{suffix}."
      else
        raise StandardError, "Erro Slack Webhook (HTTP #{response.code}): #{response.body.to_s.truncate(200)}"
      end
    end

    # Envia uma mensagem de verificação para validar o Incoming Webhook configurado.
    #
    # @return [Hash] resultado do handshake Slack
    def perform_connection_test
      webhook_url = validated_webhook_url!
      channel_label = credentials["channel_label"].to_s.strip

      response = post_slack_message(
        webhook_url,
        { text: "Platform Integration: teste de conexão Slack validado com sucesso." }
      )
      ok = response.code.to_i.between?(200, 299)

      {
        success: ok,
        message: ok ? "Webhook Slack validado com sucesso (HTTP #{response.code})." : "Slack retornou erro HTTP #{response.code}.",
        details: {
          channel: channel_label.presence || "Webhook default",
          http_code: response.code
        }
      }
    end

    private

    def validated_webhook_url!
      url = credentials["webhook_url"].to_s.strip
      raise StandardError, "Slack Incoming Webhook URL ausente." if url.blank?

      url
    end

    def build_block_kit_payload
      title_prefix = credentials["title_prefix"].to_s.strip.presence || "Hub Event"
      data = extracted_data_payload

      fields = if data.is_a?(Hash)
                 data.first(MAX_FIELDS).map do |key, value|
                   formatted_value = value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value.to_s
                   {
                     type: "mrkdwn",
                     text: "*#{key}:*\n#{formatted_value.truncate(120)}"
                   }
                 end
      else
                 [ { type: "mrkdwn", text: "*Payload:*\n#{data.to_s.truncate(240)}" } ]
      end

      blocks = [
        {
          type: "header",
          text: {
            type: "plain_text",
            text: title_prefix.truncate(150),
            emoji: false
          }
        }
      ]
      blocks << { type: "section", fields: fields } if fields.any?

      {
        text: "#{title_prefix}: #{data.to_json.truncate(180)}",
        blocks: blocks
      }
    end

    def post_slack_message(webhook_url, body)
      uri = OutboundUrlGuard.validate!(webhook_url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = 5
      http.read_timeout = 5

      request = Net::HTTP::Post.new(uri.request_uri.presence || "/")
      request["Content-Type"] = "application/json"
      request.body = body.to_json

      http.request(request)
    end
  end
end
