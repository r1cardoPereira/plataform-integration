# config/initializers/rack_attack.rb

class Rack::Attack
  # Usa o Rails.cache padrão da aplicação
  # Como configuramos solid_cache ou memory_store, ele funcionará de forma transparente.
  Rack::Attack.cache.store = Rails.cache

  ### Whitelist de Ips locais para Desenvolvimento/Testes ###
  safelist("permitir localhost") do |req|
    # Permite requisições locais sem aplicar rate limiting
    req.ip == "127.0.0.1" || req.ip == "::1"
  end

  ### Throttle: Limite Geral por IP ###
  # Permite até 100 requisições por minuto por IP para rotas gerais da API
  throttle("req/ip", limit: 100, period: 1.minute) do |req|
    # Aplica apenas para rotas sob /api/
    req.ip if req.path.start_with?("/api/")
  end

  ### Throttle: Tentativas de Login ###
  # Evita brute force no login: limite de 5 requisições por minuto por IP
  throttle("login/ip", limit: 5, period: 1.minute) do |req|
    if req.path == "/api/v1/auth/login" && req.post?
      req.ip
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
end
