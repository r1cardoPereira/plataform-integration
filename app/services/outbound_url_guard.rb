# app/services/outbound_url_guard.rb
require "ipaddr"
require "net/http"
require "resolv"
require "uri"

# Guarda de proteção contra SSRF (Server-Side Request Forgery) para requisições HTTP de saída.
# Valida esquema HTTP(S) em todos os ambientes e bloqueia hosts locais, metadata de nuvem
# e faixas de IP privadas/reservadas em produção (exceto opt-out explícito para smoke tests).
class OutboundUrlGuard
  class BlockedUrlError < StandardError; end

  ALLOWED_SCHEMES = %w[http https].freeze
  BLOCKED_HOST_PATTERNS = [
    /\Alocalhost\z/i,
    /\.localhost\z/i,
    /\.local\z/i,
    /\.internal\z/i,
    /\Ametadata\.google\.internal\z/i
  ].freeze

  BLOCKED_IP_RANGES = %w[
    0.0.0.0/8
    10.0.0.0/8
    100.64.0.0/10
    127.0.0.0/8
    169.254.0.0/16
    172.16.0.0/12
    192.0.0.0/24
    192.168.0.0/16
    198.18.0.0/15
    224.0.0.0/4
    240.0.0.0/4
    ::/128
    ::1/128
    fc00::/7
    fe80::/10
    ff00::/8
  ].map { |cidr| IPAddr.new(cidr) }.freeze

  class << self
    # Indica se a validação de rede privada/metadata está ativa no ambiente atual.
    #
    # @return [Boolean] true em produção quando ALLOW_PRIVATE_NETWORK_CONNECTORS != "true"
    def enforced?
      Rails.env.production? && ENV["ALLOW_PRIVATE_NETWORK_CONNECTORS"] != "true"
    end

    # Valida uma URL de destino contra esquemas inválidos e alvos internos (SSRF).
    #
    # @param raw_url [String] URL informada nas credenciais ou callback do conector
    # @param enforce [Boolean] aplica bloqueio de hostnames/IPs privados e resolução DNS
    # @return [URI::HTTP, URI::HTTPS] URI validada e pronta para uso
    # @raise [BlockedUrlError] se esquema, host ou IP resolvido for bloqueado
    def validate!(raw_url, enforce: enforced?)
      uri = parse_uri!(raw_url)
      return uri unless enforce

      resolve_pinned_ip!(uri)
      uri
    end

    # Constrói cliente Net::HTTP com timeouts e IP pinning contra DNS rebinding (TOCTOU).
    #
    # @param raw_url [String] URL de destino validada
    # @param open_timeout [Integer] timeout de conexão em segundos
    # @param read_timeout [Integer] timeout de leitura em segundos
    # @param enforce [Boolean] aplica bloqueio SSRF e fixa `http.ipaddr` no endereço resolvido
    # @return [Array(URI::HTTP, Net::HTTP)] par URI e cliente HTTP configurado
    def build_http(raw_url, open_timeout: 5, read_timeout: 5, enforce: enforced?)
      uri = parse_uri!(raw_url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = open_timeout
      http.read_timeout = read_timeout

      if enforce
        pinned_ip = resolve_pinned_ip!(uri)
        http.ipaddr = pinned_ip if pinned_ip
      end

      [ uri, http ]
    end

    private

    def resolve_pinned_ip!(uri)
      host = normalized_host(uri)
      if BLOCKED_HOST_PATTERNS.any? { |rx| rx.match?(host) }
        raise BlockedUrlError, "Acesso bloqueado por proteção SSRF: host interno não permitido ('#{host}')."
      end

      if (literal_ip = parse_ip(host))
        return assert_public_ip!(literal_ip, host).to_s
      end

      resolve_and_validate!(host)
    end

    def parse_uri!(raw_url)
      uri = URI.parse(raw_url.to_s.strip)
      scheme = uri.scheme&.downcase

      unless ALLOWED_SCHEMES.include?(scheme) && uri.host.present?
        raise BlockedUrlError, "URL de destino inválida ou esquema não permitido (use http ou https)."
      end

      uri
    rescue URI::InvalidURIError
      raise BlockedUrlError, "URL de destino inválida."
    end

    def normalized_host(uri)
      uri.host.to_s.downcase.delete_prefix("[").delete_suffix("]")
    end

    def parse_ip(host)
      IPAddr.new(host)
    rescue IPAddr::InvalidAddressError
      nil
    end

    def resolve_and_validate!(host)
      addresses = Resolv.getaddresses(host)
      if addresses.empty?
        raise BlockedUrlError, "Acesso bloqueado por proteção SSRF: host '#{host}' não resolveu nenhum endereço IP."
      end

      validated = addresses.filter_map do |addr|
        ip = parse_ip(addr)
        next unless ip

        assert_public_ip!(ip, host).to_s
      end
      validated.first
    rescue Resolv::ResolvError => e
      raise BlockedUrlError, "Acesso bloqueado por proteção SSRF: falha ao resolver '#{host}' (#{e.message})."
    end

    def assert_public_ip!(ip, host)
      candidate = ip.ipv4_mapped? ? ip.native : ip
      blocked = BLOCKED_IP_RANGES.any? { |range| range.family == candidate.family && range.include?(candidate) }
      if blocked
        raise BlockedUrlError, "Acesso bloqueado por proteção SSRF: host '#{host}' resolve para IP interno ou reservado (#{candidate})."
      end

      candidate
    end
  end
end
