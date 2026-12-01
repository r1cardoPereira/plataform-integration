# Platform Integration (Open-Source Event Hub)

> Hub de integração multi-tenant, event-driven e self-hosted em **Rails 8.1 + Solid Queue + PostgreSQL**, com motor de transformação JSONB e **Connector SDK declarativo** para despacho assíncrono para Webhooks HTTP, Supabase PostgREST, Slack, Salesforce e SAP.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Frontend oficial (React 19 + TypeScript + Vite): [plataform-integration-frontend](https://github.com/r1cardoPereira/plataform-integration-frontend)

---

## Arquitetura do Pipeline

```mermaid
flowchart LR
    Source["Sistemas de Origem\n(E-commerce, Apps, Webhooks)"] -->|"POST /api/v1/events\n(X-API-KEY · 202 Accepted)"| API["Rails 8 API\n(Idempotência + Tenant Scope)"]
    API -->|"Solid Queue"| Worker["ProcessEventJob"]
    Worker -->|"Regras JSONB"| Engine["MappingEngine\n(Extração + Transformação)"]
    Engine -->|"ConnectorRegistry"| Registry{"Conector Plugável\n(BaseConnector)"}
    Registry -->|"POST/PUT/PATCH + HMAC"| WH["HTTP Webhook"]
    Registry -->|"PostgREST INSERT/UPSERT"| SB["Supabase Tenant DB"]
    Registry -->|"Block Kit"| SL["Slack"]
    Registry -->|"REST / SOAP / OAuth2"| SF["Salesforce CRM"]
    Registry -->|"OData CSRF / RFC"| SAP["SAP ERP"]
```

---

## Quickstart Local (1 Comando)

Suba PostgreSQL, Redis, API Rails e Worker Solid Queue localmente:

```bash
docker compose -f docker-compose.dev.yml up -d --build
docker compose -f docker-compose.dev.yml exec web bin/rails db:prepare db:seed
```

Endpoints disponíveis:
- API Base: `http://localhost:3000`
- Swagger / OpenAPI UI: `http://localhost:3000/api-docs`
- Healthcheck: `http://localhost:3000/up`

Credenciais demo criadas pelo `db:seed`:
- **Demo Admin (`Acme Engineering`):** `dev@hub.dev` / `password123`
- **Master Admin:** `admin@hub.com` / `password123`
- **Operador Regular:** `carlos@xpto.com` / `password123`

---

## Conectores Built-in

| Chave | Conector | Categoria | Recursos Principais |
|---|---|---|---|
| `webhook` | HTTP Webhook | `generic` | `POST`/`PUT`/`PATCH`, Bearer Token, headers customizados JSON e assinatura `X-Hub-Signature-256` (HMAC-SHA256) |
| `supabase` | Supabase (PostgREST) | `database` | `INSERT` e `UPSERT` (`on_conflict`), schema configurável, validação estrita de identificadores |
| `slack` | Slack | `messaging` | Formatação automática em Block Kit (`header` + `section` fields) via Incoming Webhook |
| `salesforce` | Salesforce CRM | `crm` | REST sObjects, OAuth2 Web Flow, Refresh Token automático em `401` e SOAP Login |
| `sap` | SAP ERP | `erp` | SAP Gateway OData com handshake `X-CSRF-Token` + cookies e abstração RFC |

---

## Connector SDK & Criação de Novos Conectores

Todo conector herda de [`BaseConnector`](app/services/base_connector.rb) e declara seus metadados e campos de credenciais. O [`ConnectorRegistry`](app/services/connector_registry.rb) descobre automaticamente arquivos em `app/services/connectors/*_connector.rb`, registra no modelo `Integration`, roteia no `ProcessEventJob` e publica o schema em `GET /api/v1/connectors`:

```bash
docker compose -f docker-compose.dev.yml exec web bin/rails generate connector discord
```

Veja o passo a passo completo no [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Segurança Multi-Tenant

- **Criptografia em repouso:** `ActiveRecord::Encryption` (AES-256-GCM) para credenciais e tokens OAuth2.
- **Mascaramento de segredos:** campos declarados com `secret: true` retornam `"••••••••"` na API HTTP e são preservados em `PATCH` quando não alterados.
- **Rate Limiting:** `Rack::Attack` com Redis protegendo ingestão e autenticação.
- **Isolamento por tenant:** escopo estrito por `customer_id` em todos os recursos administrativos.

---

## Comandos de Qualidade & Testes

```bash
# Suíte RSpec completa
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rspec

# Lint (RuboCop Rails Omakase)
docker compose -f docker-compose.dev.yml exec -T web bin/rubocop

# Segurança estática
docker compose -f docker-compose.dev.yml exec -T web bin/brakeman --no-pager

# Atualizar OpenAPI/Swagger
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rake rswag:specs:swaggerize
```

---

## Licença

Distribuído sob a licença **MIT**. Consulte [LICENSE](LICENSE).
