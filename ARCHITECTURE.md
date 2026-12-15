# Arquitetura do Sistema — Platform Integration

Este documento detalha a topologia de infraestrutura, pipeline orientado a eventos, arquitetura do **Connector SDK**, fluxos de autenticação OAuth2 e esteira de CI/CD do **Platform Integration**.

---

## 1. Topologia de Produção (Self-Hosted Docker Compose)

A stack roda de forma autossuficiente em uma única VM Linux (ex.: AWS Lightsail `2 GB RAM · 2 vCPUs · 60 GB SSD`), sem dependência de banco de dados gerenciado externo.

```mermaid
graph TD
    User["Usuário / Navegador"] -->|HTTPS| Vercel["Vercel Frontend\n(React 19 · SPA)"]
    Vercel -->|API HTTPS| CF["Cloudflare Proxy"]
    CF -->|Proxy Pass| Nginx["Nginx Alpine\n(100 MB limit)"]
    Nginx -->|HTTP :3000| Puma["Rails 8.1 API · Puma\n(600 MB limit)"]
    Puma -->|SQL + JSONB + Solid Queue| PG[("PostgreSQL 16 Alpine\nVolume postgres_data · 256 MB limit")]
    Worker["Solid Queue Worker\n(300 MB limit)"] -->|Polling / Jobs| PG
    Puma -->|Cache & Rack::Attack| Redis[("Redis 7 Alpine\n150 MB limit")]
    Worker -->|HTTP / REST / SOAP / OData| Ext["Conectores Externos\n(Webhook · Supabase · Slack · Salesforce · SAP)"]
```

### Limites de Memória e Saúde no `docker-compose.yml`

| Serviço | Imagem | Limite RAM | Healthcheck / Dependência |
|---|---|---|---|
| `db` | `postgres:16-alpine` | `256M` | `pg_isready` · porta restrita `127.0.0.1:5432` · volume persistente `postgres_data` |
| `redis` | `redis:7-alpine` | `150M` | `redis-cli ping` · `maxmemory 100mb` (`allkeys-lru`) · porta `127.0.0.1:6379` |
| `web` | `ghcr.io/r1cardopereira/plataform-integration:latest` | `600M` | Aguarda `db` e `redis` saudáveis → executa `bin/rails db:prepare` → sobe Puma → `curl /up` |
| `worker` | `ghcr.io/r1cardopereira/plataform-integration:latest` | `300M` | Aguarda `web` saudável → executa `bin/rails solid_queue:start` |
| `nginx` | `nginx:alpine` | `100M` | Aguarda `web` saudável → proxy reverso nas portas `80`/`443` |

---

## 2. Pipeline de Eventos & Connector SDK

```mermaid
flowchart LR
    In["POST /api/v1/events\n(X-API-KEY)"] --> Ctrl["EventsController\n(Idempotência project_id + external_id)"]
    Ctrl -->|202 Accepted| Job["ProcessEventJob\n(Solid Queue)"]
    Job --> Map["MappingEngine +\nDataTransformer (JSONB)"]
    Map --> Reg["ConnectorRegistry.build(integration)"]
    Reg --> Conn["Subclasse de BaseConnector"]
    Conn --> Life["EventLifecycleManager\n(Status + AuditLog)"]
```

### Contrato `BaseConnector` + `ConnectorRegistry`
- **`app/services/base_connector.rb`**: DSL declarativa (`connector_key`, `connector_label`, `connector_category`, `connector_description`, `credential_field(..., secret:, options:, visible_when:)`).
- **`app/services/connector_registry.rb`**: descobre automaticamente conectores built-in e qualquer classe em `app/services/connectors/*_connector.rb`, valida `Integration#system_type`, instancia o conector em runtime e serializa o catálogo completo para `GET /api/v1/connectors`.
- **Visibilidade condicional (`visible_when`)**: regras declaradas no Ruby (como `auth_strategy` no `SalesforceConnector`, `connection_type` no `SapConnector` e `write_mode` no `Connectors::SupabaseConnector`) são consumidas diretamente pelo `ConnectorForm` no React, evitando lógica duplicada no frontend.
- **Mascaramento seguro em `PATCH`**: `IntegrationsController` mascara campos `secret: true` como `"••••••••"` no retorno JSON e preserva o valor criptografado original no banco quando o cliente reenvia a máscara ou deixa o campo em branco na edição.

---

## 3. Fluxos de Autenticação

### 3.1 Social Login OAuth2 (Google & GitHub)

```mermaid
sequenceDiagram
    autonumber
    actor User as Usuário (Browser)
    participant Front as Frontend (Vercel)
    participant API as Rails 8.1 API
    participant Provider as Google / GitHub OAuth

    User->>Front: Clica em "GitHub OAuth" ou "Google OAuth"
    Front->>API: Redireciona para /api/v1/auth/:provider
    API->>Provider: Redireciona para consentimento OAuth2
    Provider-->>User: Tela de autorização
    User->>Provider: Autoriza acesso
    Provider->>API: Callback /api/v1/auth/:provider/callback
    API->>API: User.from_omniauth + emissão de JWT (Devise::JWT)
    API-->>Front: Redirect para FRONTEND_URL?token=JWT&onboarding_required=...
```

### 3.2 Autenticação de Conectores (Exemplo: Salesforce CRM — 3 Fluxos)
- **`oauth_webflow` (Connected App):** `IntegrationsController#sync_oauth_columns` sincroniza `auth_type = "oauth2"`, `instance_url`, `oauth_client_id` e `oauth_client_secret`, habilitando o fluxo `/api/v1/integrations/:id/oauth/authorize` → callback.
- **`refresh_token` (App Client):** renovação automática de `access_token` via `grant_type=refresh_token` em respostas `401`.
- **`username_password` (SOAP / Password Grant):** login via SOAP (`/services/Soap/u/57.0`) quando sem `client_id` ou OAuth2 `grant_type=password`.

### 3.3 MCP Streamable HTTP Server & Governança de Agentes IA (`AgentToken`)

```mermaid
sequenceDiagram
    participant Agent as Agente IA (Claude / Cursor / Antigravity)
    participant Ctrl as Api::V1::McpController
    participant Auth as AgentToken (SHA-256 PAT)
    participant Srv as Mcp::Server / Mcp::Tools
    participant DB as PostgreSQL (Scope + AuditLog)

    Agent->>Ctrl: POST /api/v1/mcp (Bearer pi_mcp_...)
    Ctrl->>Auth: authenticate(raw) via secure_compare + active?
    Auth-->>Ctrl: AgentToken (customer_id + scopes)
    Ctrl->>Srv: handle(JSON-RPC 2.0)
    Srv->>DB: Executa tool escopada + grava AuditLog (event_id opcional)
    Srv-->>Agent: 200 JSON-RPC result (-32001 / -32003 / -32602 em falhas)
```

- **PAT de exibição única:** `AgentToken.generate_for!` grava apenas `token_digest` (SHA-256) e `token_prefix`; tokens revogados ou expirados falham com HTTP `401` (`-32001`).
- **Least Privilege:** `tools/list` retorna apenas tools compatíveis com `agent_token.scopes`; `tools/call` fora do escopo retorna erro JSON-RPC `-32003`.
- **Auditoria & Throttle:** `agent_token_created`, `agent_token_revoked`, `mcp_test_connector` e `mcp_retry_event` ficam registrados em `AuditLog`; `Rack::Attack` aplica `mcp/ip` (`60 req/min`).

---

## 4. Esteira de CI/CD & Zero-Disk Secrets

```mermaid
graph TD
    Push["Push / PR → main"] --> CI["GitHub Actions: CI (Ruby 3.3.14)"]

    subgraph CI_Stage ["Integração Contínua (.github/workflows/ci.yml)"]
        CI --> Scan["scan_ruby: Brakeman + Bundler Audit"]
        CI --> Lint["lint: RuboCop Rails Omakase"]
        CI --> Test["test: RSpec (193+ specs + Postgres)"]
        CI --> Smoke["self_hosted_smoke: ./bin/smoke_self_hosted (Clean-Room Compose)"]
    end

    Scan & Lint & Test & Smoke -->|Sucesso na main| CD["GitHub Actions: CD (.github/workflows/deploy.yml)"]

    subgraph CD_Stage ["Implantação Contínua"]
        CD --> Build["1. Build & Push GHCR\nghcr.io/r1cardopereira/plataform-integration:latest"]
        Build --> OIDC["2. AWS IAM OIDC Federation\n(Sem chaves fixas no GitHub)"]
        OIDC --> SM["3. AWS Secrets Manager\nplataform-integration/production (em memória)"]
        SM --> SSH["4. SSH na VM Lightsail\ndocker compose pull + up -d --no-build"]
        SSH --> Migrate["5. db:migrate + Rails.cache.clear"]
    end
```

### Decisões-Chave de Operação
- **Build fora da VM (`--no-build`):** a imagem de produção é compilada exclusivamente nos runners do GitHub Actions e publicada no GHCR; a VM Lightsail (2 GB RAM) apenas executa `docker compose pull` e `docker compose up -d --no-build --remove-orphans`, evitando OOM ou timeouts de compilação nativa.
- **Zero-Disk Secrets:** as variáveis de produção são carregadas em memória via AWS Secrets Manager durante o deploy, sem gravar `.env` em disco na VM.
- **Auditoria pré-PR:** [`bin/audit`](bin/audit) executa Brakeman, `bundler-audit check --update` e RuboCop antes de cada push/PR.

---

## 5. Limites Arquiteturais Conhecidos & Trade-offs

- **Granularidade de Retry em Fan-out:** hoje o retry exponencial reexecuta `ProcessEventJob` no nível do `Event`. Quando um `event_type` possui múltiplos conectores e apenas um falha, destinos idempotentes (como Supabase `upsert`) evitam efeitos colaterais; a evolução natural para alta escala é mover o retry para registros individuais de entrega `(event_id, mapping_id)`.
- **Métricas em Multi-Container (`web` vs `worker`):** os gauges de domínio em `GET /metrics` (`platform_events_total`, `platform_jobs_total`, `platform_integrations_total`) consultam o PostgreSQL e refletem o cluster inteiro; contadores in-memory de `ActiveJob` residem no processo do `worker`, exigindo exportador dedicado/OpenTelemetry ou agregação em Redis em topologias distribuídas.
- **Retenção & Particionamento JSONB:** `DataRetentionJob` remove eventos finalizados antigos por janela configurável (`DATA_RETENTION_DAYS`); para volumetria contínua elevada, recomenda-se particionamento mensal declarativo no PostgreSQL 16.

---

## 6. Registros de Decisão Arquitetural (ADRs)

Consulte os documentos históricos e decisões detalhadas em [`docs/decisions/`](docs/decisions/) e o guia de integração em [`docs/integration_guide.md`](docs/integration_guide.md).
