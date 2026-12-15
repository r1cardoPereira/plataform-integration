# config/initializers/rack_attack.rb

class Rack::Attack
  # Usa o Rails.cache padrão da aplicação
  # Como configuramos solid_cache ou memory_store, ele funcionará de forma transparente.
  Rack::Attack.cache.store = Rails.cache

  ### Whitelist de IPs locais para Desenvolvimento/Testes ###
  safelist("permitir localhost") do |req|
    req.ip == "127.0.0.1" || req.ip == "::1"
  end

  ### Throttle: Health Checks e Pings (rotas públicas sem auth) ###
  # Limite extremamente conservador: 10 req/minuto por IP.
  # /up, /health e /ping são apenas pings ao servidor — não precisam de
  # mais do que 1 chamada a cada poucos segundos para monitoramento legítimo.
  # Qualquer flood acima disso é abuso ou DDoS.
  HEALTH_PATHS = %w[
    / /up /health /ping
    /api/v1/up /api/v1/health /api/v1/ping
  ].freeze

  throttle("health/ip", limit: 10, period: 1.minute) do |req|
    req.ip if HEALTH_PATHS.include?(req.path)
  end

  # Bloqueio em produção para /api-docs (opcional via ENV['DISABLE_SWAGGER_IN_PROD'])
  blocklist("bloquear api-docs em producao") do |req|
    ENV["DISABLE_SWAGGER_IN_PROD"] == "true" && req.path.start_with?("/api-docs")
  end

  # Bloqueio total em produção para /mock_receiver (endpoint de desenvolvimento)
  blocklist("bloquear mock_receiver em producao") do |req|
    Rails.env.production? && req.path.start_with?("/api/v1/mock_receiver")
  end

  ### Throttle: Limite Geral por IP ###
  # Permite até 100 requisições por minuto por IP para rotas gerais da API (exclui ingestão, que tem limite próprio de 200/min)
  throttle("req/ip", limit: 100, period: 1.minute) do |req|
    ingestion_post = (req.path == "/api/v1/events" && req.post?)
    req.ip if req.path.start_with?("/api/") && !HEALTH_PATHS.include?(req.path) && !ingestion_post
  end

  ### Throttle: Tentativas de Login — por IP ###
  # Limite por IP: 5 tentativas/minuto — bloqueia força-bruta simples
  throttle("login/ip", limit: 5, period: 1.minute) do |req|
    req.ip if req.path == "/api/v1/auth/login" && req.post?
  end

  ### Throttle: Tentativas de Login — por e-mail ###
  # Limite por e-mail: 10 tentativas/hora — bloqueia credential stuffing
  # distribuído (rotação de IPs diferentes para o mesmo alvo)
  throttle("login/email", limit: 10, period: 1.hour) do |req|
    if req.path == "/api/v1/auth/login" && req.post?
      begin
        body = JSON.parse(req.body.read)
        body.dig("user", "email")&.downcase&.strip
      rescue StandardError
        nil
      end
    end
  end

  ### Throttle: Ingestão de Eventos ###
  # Limite específico para ingestão de eventos para proteger a infraestrutura
  # Permite até 200 requisições por minuto por IP
  throttle("events/ip", limit: 200, period: 1.minute) do |req|
    if req.path.start_with?("/api/v1/events") && req.post?
      req.ip
    end
  end

  ### Throttle: MCP Server (Streamable HTTP) ###
  throttle("mcp/ip", limit: 60, period: 1.minute) do |req|
    req.ip if req.path == "/api/v1/mcp"
  end

  ### Customização da Resposta de Bloqueio (429 Too Many Requests) ###
  self.throttled_responder = lambda do |request_env|
    # Em Rack::Attack v6+, o parâmetro é um objeto Rack::Attack::Request,
    # por isso acessamos o hash de ambiente usando o método `.env`.
    match_data = request_env.env["rack.attack.match_data"]
    now = match_data[:epoch_time]

    # Calcula quanto tempo falta para expirar o bloqueio
    retry_after = match_data[:period] - (now % match_data[:period])

    # Cabeçalhos padrão de rate limit
    headers = {
      "Content-Type" => "application/json",
      "Retry-After" => retry_after.to_s,
      "RateLimit-Limit" => match_data[:limit].to_s,
      "RateLimit-Remaining" => "0",
      "RateLimit-Reset" => (now + retry_after).to_s
    }

    body = {
      error: "Limite de requisições excedido",
      message: "Você realizou muitas requisições em um curto período de tempo. Por favor, aguarde antes de tentar novamente.",
      retry_after_seconds: retry_after
    }.to_json

    [ 429, headers, [ body ] ]
  end

  # Tratamento defensivo (Fail-Open): Se o cache falhar, permite a requisição
  # em vez de derrubar a API inteira.
  ActiveSupport::Notifications.subscribe("rack_attack.error") do |name, start, finish, id, payload|
    Rails.logger.error("[Rack::Attack] Erro interno no cache: #{payload[:error].message}")
  end

  ### Resposta customizada para IPs bloqueados por blocklist (403 Forbidden) ###
  # Aplica aos blocklists de /api-docs e /mock_receiver em produção.
  self.blocklisted_responder = lambda do |request_env|
    [
      403,
      { "Content-Type" => "application/json" },
      [ { error: "Acesso negado", message: "Este recurso não está disponível." }.to_json ]
    ]
  end
end
