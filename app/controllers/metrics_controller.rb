# app/controllers/metrics_controller.rb
require "ipaddr"

# Expõe métricas operacionais e de negócio no formato Prometheus (text/plain 0.0.4).
# Protegido por `METRICS_AUTH_TOKEN` (Bearer) ou restrito à rede privada em produção.
class MetricsController < ActionController::API
  PRIVATE_IP_RANGES = %w[
    127.0.0.0/8
    ::1/128
    10.0.0.0/8
    172.16.0.0/12
    192.168.0.0/16
  ].map { |cidr| IPAddr.new(cidr) }.freeze

  before_action :authorize_metrics_access!

  # GET /metrics
  #
  # @return [String] métricas Prometheus text format 0.0.4
  def show
    render plain: Observability::PrometheusExporter.render,
           content_type: "text/plain; version=0.0.4; charset=utf-8"
  end

  private

  def authorize_metrics_access!
    expected_token = ENV["METRICS_AUTH_TOKEN"].to_s
    if expected_token.present?
      provided = bearer_token
      unless provided.bytesize == expected_token.bytesize &&
             ActiveSupport::SecurityUtils.secure_compare(provided, expected_token)
        render json: { error: "Não autorizado." }, status: :unauthorized
      end
      return
    end

    return unless Rails.env.production?
    return if private_ip?(request.remote_ip)

    render json: { error: "Acesso restrito a scrapes internos ou via METRICS_AUTH_TOKEN." },
           status: :forbidden
  end

  def bearer_token
    header = request.headers["Authorization"].to_s
    scheme, token = header.split(" ", 2)
    return "" unless scheme&.casecmp("Bearer")&.zero?

    token.to_s
  end

  def private_ip?(raw_ip)
    ip = IPAddr.new(raw_ip.to_s)
    candidate = ip.ipv4_mapped? ? ip.native : ip
    PRIVATE_IP_RANGES.any? { |range| range.family == candidate.family && range.include?(candidate) }
  rescue IPAddr::InvalidAddressError
    false
  end
end
