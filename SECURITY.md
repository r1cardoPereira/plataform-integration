# Security Policy

## Controles de Segurança Implementados

- **Criptografia em repouso:** Credenciais de integrações e tokens OAuth2 são criptografados com `ActiveRecord::Encryption` (AES-256-GCM).
- **Mascaramento na API:** Campos marcados como `secret: true` no schema do conector são substituídos por `"••••••••"` em `GET /api/v1/integrations` e preservados em `PATCH` quando enviados mascarados.
- **Isolamento multi-tenant:** Consultas administrativas filtram estritamente pelo `customer_id` do usuário autenticado via JWT.
- **Rate limiting:** `Rack::Attack` com Redis protege rotas de ingestão (`200/min`), API (`100/min`), MCP (`60/min`) e autenticação.
- **SSRF Guard com IP Pinning (`OutboundUrlGuard`):** bloqueia metadata de nuvem (`169.254.169.254`, `metadata.google.internal`), loopback, RFC1918, IPv6 internos e fixa `http.ipaddr` em `build_http` contra DNS rebinding (TOCTOU).
- **OAuth2 `state` assinado (`MessageVerifier`):** callbacks de integração exigem `state` assinado com expiração de 15 minutos e conferência estrita de `customer_id` e `provider`.
- **Tokens MCP (`AgentToken`) & `/metrics`:** PATs armazenados em SHA-256 (`secure_compare`) com escopos mínimos; `/metrics` protegido por `METRICS_AUTH_TOKEN` ou allowlist de rede privada em produção.
- **Proteção de identificadores PostgREST:** O conector Supabase valida nomes de tabela, schema e coluna `on_conflict` contra `\A[a-zA-Z_][a-zA-Z0-9_]*\z`.

## Recomendações para Produção Crítica

- Em ambientes atrás de proxy reverso TLS dedicado, avalie habilitar `config.force_ssl`, `config.assume_ssl` e `config.hosts` em `config/environments/production.rb`.
- Para SSO social com requisitos estritos de histórico/proxy, prefira trocar o redirect com JWT na query string por um código efêmero de uso único trocado via `POST` ou cookie `HttpOnly; Secure`.

## Reportando Vulnerabilidades

Se você encontrar uma vulnerabilidade de segurança:

1. **Não abra uma issue pública** com detalhes de exploração.
2. Envie um relato privado usando **GitHub Security Advisories** ("Report a vulnerability" na aba Security do repositório).
3. Inclua passos para reproduzir e impacto estimado. Retornaremos com avaliação inicial em até 72 horas.
