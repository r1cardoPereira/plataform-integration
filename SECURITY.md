# Security Policy

## Controles de Segurança Implementados

- **Criptografia em repouso:** Credenciais de integrações e tokens OAuth2 são criptografados com `ActiveRecord::Encryption` (AES-256-GCM).
- **Mascaramento na API:** Campos marcados como `secret: true` no schema do conector são substituídos por `"••••••••"` em `GET /api/v1/integrations` e preservados em `PATCH` quando enviados mascarados.
- **Isolamento multi-tenant:** Consultas administrativas filtram estritamente pelo `customer_id` do usuário autenticado via JWT.
- **Rate limiting:** `Rack::Attack` com Redis protege rotas de ingestão e autenticação.
- **Proteção de identificadores PostgREST:** O conector Supabase valida nomes de tabela, schema e coluna `on_conflict` contra `\A[a-zA-Z_][a-zA-Z0-9_]*\z`.

## Reportando Vulnerabilidades

Se você encontrar uma vulnerabilidade de segurança:

1. **Não abra uma issue pública** com detalhes de exploração.
2. Envie um relato privado usando **GitHub Security Advisories** ("Report a vulnerability" na aba Security do repositório).
3. Inclua passos para reproduzir e impacto estimado. Retornaremos com avaliação inicial em até 72 horas.
