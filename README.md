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

### Observabilidade & Contrato OpenAPI (Swagger)
| Dashboard & Métricas | Swagger / OpenAPI 3.0 (`/api-docs`) |
|---|---|
| ![Dashboard e Métricas](docs/screenshots/07-dashboard-metrics.png) | ![Swagger UI](docs/screenshots/08-swagger-openapi.png) |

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

## Quickstart Local (Desenvolvimento em 1 Comando)

Pré-requisitos: **Docker** e **Docker Compose**.

```bash
docker compose -f docker-compose.dev.yml up -d --build
docker compose -f docker-compose.dev.yml exec web bin/rails db:prepare db:seed
```

Endpoints locais:
- **API Base:** `http://localhost:3000`
- **Swagger / OpenAPI UI:** `http://localhost:3000/api-docs`
- **Healthcheck:** `http://localhost:3000/up`

Contas demo provisionadas pelo `db:seed` (apenas em `development` ou quando `ALLOW_DEMO_SEED=true`):
- **Admin Tenant (`Acme Engineering`):** `dev@hub.dev` / `password123`
- **Master Admin:** `admin@hub.com` / `password123`
- **Operador Regular:** `carlos@xpto.com` / `password123`

### Teste de ingestão via `cURL`

```bash
curl -X POST http://localhost:3000/api/v1/events \
  -H "Content-Type: application/json" \
  -H "X-API-KEY: <API_KEY_DO_PROJETO>" \
  -d '{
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
  }'
```

---

## Deploy Self-Hosted em Produção (`docker-compose.yml`)

O [`docker-compose.yml`](docker-compose.yml) sobe a stack completa de produção com **PostgreSQL 16**, **Rails 8 API (Puma)**, **Solid Queue Worker**, **Redis 7** e **Nginx**, dimensionada para instâncias a partir de **2 GB RAM / 2 vCPUs** (`~1,4 GB` de soma de limites de memória).

```bash
cp .env.example .env
# Preencha POSTGRES_PASSWORD, SECRET_KEY_BASE, AR_ENCRYPTION_* e URLs de produção
docker compose up -d --build
```

Na inicialização, o serviço `web` executa `./bin/rails db:prepare` automaticamente (criando bancos/tabelas `primary`, `cache`, `queue` e `cable`) antes de liberar o healthcheck `/up` para o `worker` e o `nginx`.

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
| `CORS_ORIGINS` | Sim | Origens autorizadas separadas por vírgula (em produção, `localhost` é bloqueado por padrão). |
| `GOOGLE_CLIENT_ID` / `_SECRET` | Não | OAuth2 Social Login Google. |
| `GITHUB_CLIENT_ID` / `_SECRET` | Não | OAuth2 Social Login GitHub. |
| `DATA_RETENTION_DAYS` | Não | Dias de retenção para `DataRetentionJob` limpar eventos `SUCCESS`/`FAILED` antigos (padrão `30`; `0` desativa). |
| `ALLOW_DEMO_SEED` / `API_BASE_URL` / `DEMO_SEED_PASSWORD` | Não | Permite rodar `db:seed` controlado em ambientes de demonstração pública. |

---

## Segurança Multi-Tenant

- **Criptografia em repouso:** `ActiveRecord::Encryption` (AES-256-GCM) nas credenciais e tokens OAuth2 das integrações.
- **Mascaramento de segredos:** campos declarados com `secret: true` retornam `"••••••••"` na API HTTP e são preservados em `PATCH` quando o usuário não envia novo valor.
- **Rate Limiting & Bloqueios:** `Rack::Attack` apoiado em Redis limita tentativas de login por IP/e-mail e ingestão, além de bloquear `/api/v1/mock_receiver` em produção.
- **Isolamento estrito:** consultas administrativas sempre escopadas por `current_customer` (`customer_id`), com revogação de JWT via `JwtDenylist`.

---

## Qualidade, Auditoria Pré-PR & Testes

```bash
# Auditoria pré-PR (Brakeman + bundler-audit com atualização de CVEs + RuboCop)
./bin/audit

# Smoke test clean-room self-hosted (Postgres 16 vazio + Redis + Web + Worker + Nginx + HMAC)
./bin/smoke_self_hosted

# Suíte RSpec completa (169 specs)
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rspec

# Atualizar OpenAPI/Swagger a partir dos specs Rswag
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rake rswag:specs:swaggerize
```

---

## Licença

Distribuído sob a licença **MIT**. Consulte [LICENSE](LICENSE).
