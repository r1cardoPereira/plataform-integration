# Platform Integration — Open-Source Event Hub API

> Hub de integração multi-tenant, event-driven e 100% self-hosted construído em **Ruby 3.3.14 + Rails 8.1 (`--api`) + PostgreSQL 16 (JSONB) + Solid Queue + Redis**. Receba eventos uma única vez, transforme payloads sem redeploy e entregue em múltiplos destinos com criptografia **AES-256-GCM**, auditoria transacional e **Connector SDK declarativo em 1 arquivo**.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Ruby](https://img.shields.io/badge/Ruby-3.3.14-CC342D?logo=ruby&logoColor=white)](.ruby-version)
[![Rails](https://img.shields.io/badge/Rails-8.1.4.1-D30001?logo=rubyonrails&logoColor=white)](Gemfile.lock)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](docker-compose.yml)

- **Control Plane (Frontend React 19):** [plataform-integration-frontend](https://github.com/r1cardoPereira/plataform-integration-frontend)
- **Live Demo (Frontend):** https://plataform-integration.vercel.app
- **Documentação Técnica:** [ARCHITECTURE.md](ARCHITECTURE.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [ADRs](docs/decisions/)

---

## Visão Visual do Ecossistema

### Control Plane & Catálogo de Conectores
![Platform Integration — Tela Inicial e Catálogo](docs/screenshots/01-home-catalog.png)

### Conectores Gerados pelo `ConnectorRegistry` & Fluxos Condicionais (`visible_when`)
| Conectores Ativos (Segredos Mascarados) | Formulário Dinâmico Salesforce (3 Fluxos) |
|---|---|
| ![Conexões de Saída](docs/screenshots/04-connectors-list.png) | ![Fluxos de Autenticação Salesforce](docs/screenshots/05-salesforce-auth-flows.png) |

### Observabilidade, Simulador & Contrato OpenAPI
| Dashboard & Métricas | Swagger / OpenAPI 3.0 (`/api-docs`) |
|---|---|
| ![Dashboard e Métricas](docs/screenshots/07-dashboard-metrics.png) | ![Swagger UI](docs/screenshots/08-swagger-openapi.png) |

### Simulador de Eventos na UI & MCP Server (Agentes IA)
| Simulador de Eventos (`202` + `409` Idempotência) | Agentes IA — MCP Server (`pi_mcp_...`) |
|---|---|
| ![Simulador de Eventos](docs/screenshots/09-event-simulator-409.png) | ![Agentes IA MCP](docs/screenshots/10-mcp-agent-tokens.png) |

---

## Por que o Platform Integration existe?

Conectar eventos internos (pedidos pagos, leads, webhooks de ERP/pagamentos) a CRMs, bancos de dados e canais de operação costuma levar a dois extremos ruins:
1. **Scripts pontuais sem observabilidade**, sem idempotência, sem retry e com segredos espalhados.
2. **iPaaS comerciais cobrados por tarefa executada**, com vendor lock-in e dados trafegando fora da sua infraestrutura.

O Platform Integration resolve isso com um core enxuto, auditável e extensível sob licença **MIT**:
- **Ingestão assíncrona (`202 Accepted`)** com idempotência garantida por `(project_id, external_id)`.
- **Transformação declarativa em JSONB** (`MappingEngine` + `DataTransformer`) editável pela UI sem redeploy.
- **Connector SDK em 1 arquivo Ruby (`BaseConnector`)** que registra a rota, mascara segredos e gera automaticamente o formulário no frontend via `GET /api/v1/connectors`.
- **PostgreSQL 16 self-hosted** no próprio `docker-compose.yml` — zero dependência obrigatória de bancos gerenciados externos.

---

## Arquitetura do Pipeline

```mermaid
flowchart LR
    Source["Sistemas de Origem\n(E-commerce, Apps, Webhooks)"] -->|"POST /api/v1/events\n(X-API-KEY · 202 Accepted)"| API["Rails 8.1 API\n(Idempotência + Tenant Scope)"]
    API -->|"Solid Queue"| Worker["ProcessEventJob"]
    Worker -->|"Regras JSONB (GIN)"| Engine["MappingEngine\n(Extração + Transformação)"]
    Engine -->|"ConnectorRegistry"| Registry{"Conector Plugável\n(BaseConnector)"}
    Registry -->|"POST/PUT/PATCH + HMAC"| WH["HUB-01 · HTTP Webhook"]
    Registry -->|"PostgREST INSERT/UPSERT"| SB["HUB-02 · Supabase DB"]
    Registry -->|"Block Kit"| SL["HUB-03 · Slack"]
    Registry -->|"OAuth2 / Refresh / SOAP"| SF["HUB-04 · Salesforce CRM"]
    Registry -->|"OData CSRF / RFC"| SAP["HUB-05 · SAP ERP"]
    Worker -->|"Ciclo Transacional"| Audit[("AuditLog & Job Status")]
```

---

## Conectores Built-in

| Código | Chave (`system_type`) | Conector | Categoria | Recursos & Autenticação |
|---|---|---|---|---|
| `HUB-01` | `webhook` | **HTTP Webhook** | `generic` | `POST`/`PUT`/`PATCH`, Bearer Token, headers JSON customizados e assinatura `X-Hub-Signature-256` (HMAC-SHA256). |
| `HUB-02` | `supabase` | **Supabase (PostgREST)** | `database` | `INSERT` e `UPSERT` (`on_conflict` condicional via `visible_when`), schema configurável e validação estrita contra path traversal. |
| `HUB-03` | `slack` | **Slack** | `messaging` | Mensagens estruturadas em Block Kit (`header` + `section` fields) via Incoming Webhook. |
| `HUB-04` | `salesforce` | **Salesforce CRM** | `crm` | Seletor explícito de 3 fluxos (`auth_strategy` + `visible_when`): **OAuth 2.0 Web Flow**, **OAuth 2.0 Refresh Token** (refresh automático em `401`) e **Usuário & Senha (SOAP / Password Grant)**. |
| `HUB-05` | `sap` | **SAP ERP** | `erp` | Seletor `connection_type` (`odata` vs `rfc` com `visible_when`), handshake `X-CSRF-Token` + cookies e abstração RFC. |

---

## Connector SDK (1 Arquivo → Backend + Frontend Dinâmico)

Todo conector herda de [`BaseConnector`](app/services/base_connector.rb) e declara metadados, campos secretos (`secret: true`) e regras de visibilidade condicional (`visible_when`). O [`ConnectorRegistry`](app/services/connector_registry.rb) descobre automaticamente arquivos em `app/services/connectors/*_connector.rb`:

```mermaid
sequenceDiagram
    participant Dev as Conector Ruby (BaseConnector)
    participant Reg as ConnectorRegistry
    participant API as GET /api/v1/connectors
    participant UI as React ConnectorForm

    Dev->>Reg: Declara key, label, credential_field(secret:, visible_when:)
    Reg->>API: Publica catálogo JSON com schemas e opções
    UI->>API: Carrega catálogo ao abrir "Nova Conexão"
    UI->>UI: Renderiza campos dinâmicos, máscaras AES-256 e regras visible_when
```

### Gere um novo conector em segundos

```bash
docker compose -f docker-compose.dev.yml exec web bin/rails generate connector discord
```

Exemplo mínimo (`app/services/connectors/discord_connector.rb`):

```ruby
module Connectors
  class DiscordConnector < BaseConnector
    connector_key "discord"
    connector_label "Discord Webhook"
    connector_category "messaging"
    connector_description "Envia alertas estruturados para canais Discord."

    credential_field :webhook_url, label: "Webhook URL", type: "url", required: true, secret: true
    credential_field :mode, label: "Formato", type: "select", default: "embed",
                     options: [ { value: "embed", label: "Rich Embed" }, { value: "plain", label: "Texto simples" } ]
    credential_field :embed_color, label: "Cor Hex", type: "text",
                     visible_when: { field: "mode", equals: "embed" }

    protected

    def execute_delivery
      # Usa `credentials["webhook_url"]` e `extracted_data_payload`
    end

    def perform_connection_test
      # Handshake usado por POST /api/v1/integrations/:id/test
    end
  end
end
```

---

## MCP Server para Agentes de IA (`POST /api/v1/mcp`)

O hub expõe nativamente um servidor **MCP (Model Context Protocol) Streamable HTTP** (`JSON-RPC 2.0`) para que agentes como **Claude Desktop**, **Cursor** ou **Antigravity** inspecionem eventos, validem conectores e executem retry com governança multi-tenant.

```mermaid
sequenceDiagram
    participant Agent as Agente IA (Claude / Cursor / Antigravity)
    participant MCP as POST /api/v1/mcp (Mcp::Server)
    participant Tools as Mcp::Tools (Tenant Scope)
    participant Audit as Solid Queue & AuditLog

    Agent->>MCP: Authorization: Bearer pi_mcp_... (initialize / tools/list)
    MCP-->>Agent: Somente tools permitidas pelos escopos do AgentToken
    Agent->>MCP: tools/call retry_event (event_id)
    MCP->>Tools: Verifica escopo events:retry + customer_id
    Tools->>Audit: ProcessEventJob.perform_later + AuditLog (mcp_retry_event)
    MCP-->>Agent: Resultado JSON-RPC 2.0
```

| Tool MCP | Escopo obrigatório | O que faz | AuditLog |
|---|---|---|---|
| `list_connectors` | `connectors:read` | Lista catálogo suportado e conectores do tenant com segredos mascarados | — |
| `test_connector` | `connectors:test` | Executa handshake ativo de conectividade em uma integração do tenant | `mcp_test_connector` |
| `list_events` | `events:read` | Lista eventos filtrando por `status` ou `event_type` (limite `1..50`) | — |
| `inspect_event` | `events:read` | Retorna payload JSON completo e histórico de jobs/despachos | — |
| `retry_event` | `events:retry` | Re-enfileira evento `FAILED` no Solid Queue atribuindo o agente | `mcp_retry_event` |

### Conectar um Cliente MCP

1. No painel web, acesse **08 Agentes IA (MCP)** (`/mcp-tokens`), clique em **Novo Token MCP**, selecione os escopos e copie o segredo `pi_mcp_...` (exibição única — o servidor grava apenas o hash **SHA-256**).
2. Adicione ao `mcp.json` / `claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "platform-integration": {
      "url": "http://localhost:3000/api/v1/mcp",
      "headers": {
        "Authorization": "Bearer pi_mcp_SEU_TOKEN_AQUI"
      }
    }
  }
}
```

3. Valide o handshake direto no terminal:

```bash
curl -X POST http://localhost:3000/api/v1/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer pi_mcp_SEU_TOKEN_AQUI" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

---

## Passo a Passo Completo — Rodar Localmente (Full-Stack Self-Hosted)

Pré-requisitos: **Git**, **Docker + Docker Compose** e **Node.js 22+** (apenas para o frontend). Nenhuma conta em nuvem externa ou banco pago é necessária.

### Passo 1 — Subir a API Backend + PostgreSQL 16 + Solid Queue

```bash
git clone https://github.com/r1cardoPereira/plataform-integration.git
cd plataform-integration
docker compose -f docker-compose.dev.yml up -d --build
docker compose -f docker-compose.dev.yml exec web bin/rails db:prepare db:seed
```

Endpoints locais do backend:
- **API Base:** `http://localhost:3000`
- **Swagger / OpenAPI UI:** `http://localhost:3000/api-docs`
- **Healthcheck:** `http://localhost:3000/up`
- **MCP Streamable HTTP:** `POST http://localhost:3000/api/v1/mcp`

Contas demo provisionadas pelo `db:seed` (apenas em `development` ou quando `ALLOW_DEMO_SEED=true`):
- **Admin Tenant (`Acme Engineering`):** `dev@hub.dev` / `password123`
- **Master Admin:** `admin@hub.com` / `password123`
- **Operador Regular:** `carlos@xpto.com` / `password123`

### Passo 2 — Subir o Control Plane (Frontend React 19)

```bash
git clone https://github.com/r1cardoPereira/plataform-integration-frontend.git
cd plataform-integration-frontend
cp .env.example .env
npm ci
npm run dev
```

*(Dica Linux)* Se atingir limite de file watchers (`EMFILE`) com `npm run dev`, rode o bundle de preview:

```bash
VITE_API_URL=http://localhost:3000 npm run build && npx vite preview --port 3001 --strictPort
```

Acesse `http://localhost:3001`.

### Passo 3 — Testar o Pipeline em 30 Segundos (Sem Terminal ou via `cURL`)

1. Faça login com `dev@hub.dev` / `password123`.
2. Em **01 Projetos & API Keys**, clique em **Simular Evento** no projeto `E-commerce Events Hub`.
3. Dispare o evento uma vez (`HTTP 202 — Aceito na fila`) e acompanhe o processamento do Solid Queue; dispare uma segunda vez mantendo o mesmo `external_id` para ver a trava de idempotência (`HTTP 409 — Conflito`).
4. *(Opcional)* Teste o MCP abrindo **08 Agentes IA (MCP)** e gerando um token `pi_mcp_...`.

Ou envie direto via `cURL`:

```bash
curl -X POST http://localhost:3000/api/v1/events \
  -H "Content-Type: application/json" \
  -H "X-API-KEY: <API_KEY_DO_PROJETO>" \
  -d '{
    "event": {
      "external_id": "evt_demo_001",
      "event_type": "order.paid",
      "payload": {
        "data": {
          "id": "ORD-2026-001",
          "status": "paid",
          "amount": 49900,
          "customer": { "email": "cto@acme.dev" }
        }
      }
    }
  }'
```

### Passo 4 — Validação Clean-Room Self-Hosted (CI Local em 1 Comando)

Antes de abrir qualquer repositório ou fazer deploy, valide que o projeto sobe **do zero** com volume `postgres:16-alpine` vazio, `redis`, `web`, `worker` e `nginx`, sem acesso à internet externa:

```bash
./bin/smoke_self_hosted
```

O script cria containers efêmeros em portas isoladas e verifica 8 etapas reais: `db:prepare` em banco vazio, Nginx `/up` (`200`), OpenAPI (`200`), blocklist `/mock_receiver` em produção (`403`), `db:seed` + login JWT, catálogo de 5 conectores, handshake ativo e entrega assíncrona no Solid Queue com assinatura **HMAC-SHA256** (`X-Hub-Signature-256`) e `AuditLog`.

---

## Deploy Self-Hosted em Produção (`docker-compose.yml`)

O [`docker-compose.yml`](docker-compose.yml) sobe a stack completa de produção com **PostgreSQL 16**, **Rails 8 API (Puma)**, **Solid Queue Worker**, **Redis 7** e **Nginx**, dimensionada para instâncias a partir de **2 GB RAM / 2 vCPUs** (`~1,4 GB` de soma de limites de memória).

```bash
cp .env.example .env

# Gere segredos criptográficos fortes (copie as saídas para o .env):
openssl rand -hex 24   # POSTGRES_PASSWORD (apenas [A-Za-z0-9_-])
openssl rand -hex 64   # SECRET_KEY_BASE
openssl rand -hex 16   # AR_ENCRYPTION_PRIMARY_KEY
openssl rand -hex 16   # AR_ENCRYPTION_DETERMINISTIC_KEY
openssl rand -hex 16   # AR_ENCRYPTION_KEY_DERIVATION_SALT

docker compose up -d --build
```

Na inicialização, o serviço `web` executa `./bin/rails db:prepare` automaticamente (criando bancos/tabelas `primary`, `cache`, `queue` e `cable`) antes de liberar o healthcheck `/up` para o `worker` e o `nginx`.

> **Checklist de Produção Contínua:**
> 1. **HTTPS / TLS:** o [`config/nginx/app.conf`](config/nginx/app.conf) escuta HTTP na porta `80`; em produção, termine TLS à frente via Cloudflare Proxy, Caddy, Certbot ou Load Balancer.
> 2. **Backup do Banco:** `postgres_data` persiste no host Docker; configure snapshots ou `pg_dump` agendado (ou informe `DATABASE_URL` apontando para Postgres gerenciado).
> 3. **Retenção:** ajuste `DATA_RETENTION_DAYS` (padrão `30` dias) para controlar a limpeza automática de eventos finalizados pelo `DataRetentionJob`.

### Principais Variáveis de Ambiente

| Variável | Obrigatória | Descrição |
|---|---|---|
| `POSTGRES_PASSWORD` | Sim (Compose) | Senha do container `db` (`postgres:16-alpine`). Use caracteres URL-safe (`[A-Za-z0-9_-]`). |
| `POSTGRES_USER` / `POSTGRES_DB` | Não | Usuário e banco padrão do Postgres local (`postgres` / `plataform_integration_production`). |
| `DATABASE_URL` | Não* | Opcional se usar o serviço `db` do Compose (montado automaticamente). Defina apenas para banco externo. |
| `SECRET_KEY_BASE` | Sim | Chave principal do Rails e assinatura dos tokens JWT (`Devise::JWT`). |
| `AR_ENCRYPTION_PRIMARY_KEY` | Sim | Chave primária `ActiveRecord::Encryption` (AES-256-GCM). |
| `AR_ENCRYPTION_DETERMINISTIC_KEY` | Sim | Chave determinística `ActiveRecord::Encryption`. |
| `AR_ENCRYPTION_KEY_DERIVATION_SALT` | Sim | Salt de derivação `ActiveRecord::Encryption`. |
| `FRONTEND_URL` | Sim | URL HTTPS pública do frontend (callbacks OAuth). |
| `API_URL` | Não | URL pública da API (usada pelo OmniAuth; quando omitida, deriva dos headers HTTP do proxy). |
| `CORS_ORIGINS` | Sim | Origens autorizadas separadas por vírgula (em produção, `localhost` é bloqueado por padrão). |
| `GOOGLE_CLIENT_ID` / `_SECRET` | Não | OAuth2 Social Login Google. |
| `GITHUB_CLIENT_ID` / `_SECRET` | Não | OAuth2 Social Login GitHub. |
| `DATA_RETENTION_DAYS` | Não | Dias de retenção para `DataRetentionJob` limpar eventos `SUCCESS`/`FAILED` antigos (padrão `30`; `0` desativa). |
| `ALLOW_DEMO_SEED` / `API_BASE_URL` / `DEMO_SEED_PASSWORD` | Não | Permite rodar `db:seed` controlado em ambientes de demonstração pública. |

---

## Segurança Multi-Tenant

- **Criptografia em repouso:** `ActiveRecord::Encryption` (AES-256-GCM) nas credenciais e tokens OAuth2 das integrações.
- **Mascaramento de segredos:** campos declarados com `secret: true` retornam `"••••••••"` na API HTTP e são preservados em `PATCH` quando o usuário não envia novo valor.
- **Tokens MCP (`AgentToken`):** prefixo `pi_mcp_` persistido apenas em resumo **SHA-256** (`ActiveSupport::SecurityUtils.secure_compare`), escopos mínimos (`events:read`, `events:retry`, `connectors:read`, `connectors:test`), expiração opcional e revogação imediata.
- **Rate Limiting & Bloqueios:** `Rack::Attack` apoiado em Redis limita tentativas de login por IP/e-mail, ingestão (`200/min`) e chamadas MCP (`mcp/ip`, `60/min`), além de bloquear `/api/v1/mock_receiver` em produção.
- **Isolamento estrito & Auditoria:** todas as queries administrativas e chamadas MCP são escopadas por `customer_id`, com revogação de JWT via `JwtDenylist` e registro completo em `AuditLog`.

---

## Qualidade, Auditoria Pré-PR & Testes

```bash
# Auditoria pré-PR (Brakeman + bundler-audit com atualização de CVEs + RuboCop)
./bin/audit

# Smoke test clean-room self-hosted (Postgres 16 vazio + Redis + Web + Worker + Nginx + HMAC)
./bin/smoke_self_hosted

# Suíte RSpec completa (179 specs · 89,21% cobertura)
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rspec

# Atualizar OpenAPI/Swagger a partir dos specs Rswag
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rake rswag:specs:swaggerize
```

---

## Licença

Distribuído sob a licença **MIT**. Consulte [LICENSE](LICENSE).
