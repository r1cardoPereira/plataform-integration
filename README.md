# Platform Integration — Open-Source Event Hub API

> Hub de integração multi-tenant, event-driven e 100% self-hosted construído em **Ruby 3.3.14 + Rails 8.1 (`--api`) + PostgreSQL 16 (JSONB) + Solid Queue + Redis**. Receba eventos uma única vez, transforme payloads sem redeploy e entregue em múltiplos destinos com criptografia **AES-256-GCM**, auditoria transacional e **Connector SDK declarativo em 1 arquivo**.

[![CI](https://github.com/r1cardoPereira/plataform-integration/actions/workflows/ci.yml/badge.svg)](https://github.com/r1cardoPereira/plataform-integration/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Ruby](https://img.shields.io/badge/Ruby-3.3.14-CC342D?logo=ruby&logoColor=white)](.ruby-version)
[![Rails](https://img.shields.io/badge/Rails-8.1.4.1-D30001?logo=rubyonrails&logoColor=white)](Gemfile.lock)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](docker-compose.yml)

- **Control Plane (Frontend React 19):** [plataform-integration-frontend](https://github.com/r1cardoPereira/plataform-integration-frontend)
- **Live Demo (Frontend):** https://plataform-integration.vercel.app
- **Documentação Técnica:** [ARCHITECTURE.md](ARCHITECTURE.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [ADRs](docs/decisions/)

---

## Visão Visual do Ecossistema

![Demo ao vivo da plataforma — ingestão 202/409, conectores dinâmicos e MCP Server](docs/screenshots/demo-tour.gif)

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

### Conectar um Cliente MCP (Local ou Produção)

1. No painel web, abra **08 Agentes IA (MCP)** (`/mcp-tokens`) e clique em **Novo Token MCP**.
2. Dê um nome identificador (ex.: `Claude Desktop — Ops`) e selecione os escopos mínimos necessários (`events:read`, `connectors:read` e, se quiser permitir ações ativas, `events:retry` / `connectors:test`).
3. Clique em **Gerar Token** e copie o segredo `pi_mcp_...` na hora (ele aparece **uma única vez**; o banco guarda apenas o hash **SHA-256**).
4. Copie o JSON gerado na tela e cole no arquivo de configuração do seu cliente (**Claude Desktop**, **Cursor** ou **Antigravity**):

> **URL automática em produção:** quando você abre o painel hospedado em uma VPS ou na Vercel (com `VITE_API_URL` ou mesmo domínio), a tela já preenche automaticamente `https://sua-api.com/api/v1/mcp` no lugar de `http://localhost:3000/api/v1/mcp`.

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

5. Valide o handshake direto no terminal (deve retornar `HTTP 200` com a lista das tools liberadas para esse token):

```bash
curl -X POST http://localhost:3000/api/v1/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer pi_mcp_SEU_TOKEN_AQUI" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

**Exemplos do que você já pode pedir ao agente conectado:**
- *"Lista os eventos com status FAILED de hoje e me mostra qual conector falhou."*
- *"Testa a conectividade do conector Webhook e confirma a latência."*
- *"Reprocessa o evento que falhou por timeout e confirma na auditoria."*

---

## Passo a Passo Completo — Rodar Localmente (Full-Stack Self-Hosted)

Você precisa apenas de **Git**, **Docker + Docker Compose** e **Node.js 22+** (para o painel web). **Não exige conta AWS, Supabase ou banco externo pago.**

### Passo 1 — Clonar e subir o Backend (API Rails 8 + PostgreSQL 16 + Redis + Solid Queue)

```bash
# 1. Baixe o repositório da API e entre na pasta
git clone https://github.com/r1cardoPereira/plataform-integration.git
cd plataform-integration

# 2. Suba banco (db), cache (redis), API (web) e worker de filas (worker)
#    (o primeiro build leva cerca de 1 a 2 minutos)
docker compose -f docker-compose.dev.yml up -d --build

# 3. Crie o banco, rode as migrations e popule os dados de demonstração
docker compose -f docker-compose.dev.yml exec web bin/rails db:prepare db:seed
```

Se tudo subiu bem, o healthcheck `curl http://localhost:3000/up` responderá `HTTP 200`. O `db:seed` cria automaticamente uma organização demo (`Acme Engineering`), um projeto pronto (`E-commerce Events Hub`), 3 conectores configurados e estas contas de acesso:

| Papel | E-mail | Senha | O que pode fazer |
|---|---|---|---|
| **Admin Tenant (`Acme Engineering`)** | `dev@hub.dev` | `password123` | Criar projetos, conectores, mapeamentos, simular eventos e gerar tokens MCP |
| **Master Admin** | `admin@hub.com` | `password123` | Tudo acima + gerenciar tenants e usuários globais (`/admin`) |
| **Operador Regular** | `carlos@xpto.com` | `password123` | Modo leitura (API Keys e mutações ficam ocultas) |

Endpoints úteis locais:
- **API Base:** `http://localhost:3000`
- **Documentação Interativa (Swagger / OpenAPI):** `http://localhost:3000/api-docs`
- **Healthcheck:** `http://localhost:3000/up`
- **MCP Server (Agentes IA):** `POST http://localhost:3000/api/v1/mcp`

### Passo 2 — Clonar e subir o Painel Web (Frontend React 19)

Em outro terminal:

```bash
git clone https://github.com/r1cardoPereira/plataform-integration-frontend.git
cd plataform-integration-frontend
cp .env.example .env
npm ci
npm run dev
```

*(Dica no Linux)* Se o `npm run dev` acusar erro `EMFILE: too many open files` por limite de watchers do sistema, suba pelo bundle de preview apontando para a API local:

```bash
VITE_API_URL=http://localhost:3000 npm run build && npx vite preview --port 3001 --strictPort
```

Abra **`http://localhost:3001`** no navegador.

### Passo 3 — Primeiro Teste Guiado em 1 Minuto (Pelo Navegador ou Terminal)

**Pelo navegador (recomendado — sem usar `cURL`):**
1. Faça login com **`dev@hub.dev`** e senha **`password123`**.
2. Em **01 Projetos & API Keys**, clique em **Ativar Projeto** no card `E-commerce Events Hub` (isso libera os menus `02` a `07` na barra lateral).
3. Clique em **Simular Evento** no mesmo card (ou no topo de **04 Mesa de Eventos**), mantenha o preset **Pedido Pago** e clique em **Disparar Evento**.
4. Observe a resposta **`HTTP 202 — Aceito na fila`** e o card **STATUS NO WORKER** atualizando com o processamento real do Solid Queue.
5. Clique em **Disparar Evento** **uma segunda vez sem trocar o `EXTERNAL ID`** — o painel exibirá o alerta âmbar **`HTTP 409 — Idempotência (Duplicado)`**, provando que eventos repetidos não são reprocessados por acidente.
6. Abra **04 Mesa de Eventos** e **06 Logs de Auditoria** para ver o payload salvo e a trilha completa.

**Pelo terminal (alternativa via `cURL`):**

```bash
# Substitua <API_KEY_DO_PROJETO> pela chave exibida em "01 Projetos & API Keys"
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

### Passo 4 — Validação Clean-Room Self-Hosted (1 Comando)

Quer ter certeza de que tudo funciona **do zero**, sem restos de cache local, sem banco externo e sem acesso à internet? Execute:

```bash
./bin/smoke_self_hosted
```

Esse script sobe uma stack isolada em portas efêmeras com volume `postgres:16-alpine` vazio, gera segredos em memória e testa 8 etapas de ponta a ponta (incluindo entrega assíncrona via Solid Queue com assinatura **HMAC-SHA256** e `AuditLog`), limpando todos os containers e volumes ao terminar.

### Parar, Resetar e Solução Rápida de Problemas

```bash
# Parar os containers mantendo os dados no banco local:
docker compose -f docker-compose.dev.yml down

# Parar e apagar tudo para recomeçar do zero:
docker compose -f docker-compose.dev.yml down -v
```

- **Conflito de porta (`5432`, `6379` ou `3000` já em uso):** informe portas livres via variáveis de ambiente: `WEB_PORT=3005 DB_PORT=5433 REDIS_PORT=6380 docker compose -f docker-compose.dev.yml up -d`.
- **Erro `EMFILE` no frontend Linux:** use `VITE_API_URL=http://localhost:3000 npm run build && npx vite preview --port 3001 --strictPort`.
- **Erro de CORS em produção:** inclua o domínio exato do frontend (ex.: `https://meu-hub.vercel.app`) em `CORS_ORIGINS` no `.env` do backend.

---

## Deploy Self-Hosted em Produção (`docker-compose.yml`)

O [`docker-compose.yml`](docker-compose.yml) sobe a stack completa de produção (**PostgreSQL 16**, **Rails 8 API**, **Solid Queue Worker**, **Redis 7** e **Nginx**) dimensionada para uma VPS Linux simples a partir de **2 GB RAM / 2 vCPUs** (`~1,4 GB` de limites de memória).

1. **Clone na VPS e crie o `.env`:**

```bash
git clone https://github.com/r1cardoPereira/plataform-integration.git
cd plataform-integration
cp .env.example .env
```

2. **Gere os 5 segredos obrigatórios e preencha no `.env`:**

```bash
openssl rand -hex 24   # POSTGRES_PASSWORD (use apenas [A-Za-z0-9_-])
openssl rand -hex 64   # SECRET_KEY_BASE
openssl rand -hex 16   # AR_ENCRYPTION_PRIMARY_KEY
openssl rand -hex 16   # AR_ENCRYPTION_DETERMINISTIC_KEY
openssl rand -hex 16   # AR_ENCRYPTION_KEY_DERIVATION_SALT
```

3. **Defina os domínios públicos no `.env`:**
   - `FRONTEND_URL=https://seu-painel.com`
   - `CORS_ORIGINS=https://seu-painel.com`
   - `API_URL=https://api.seu-dominio.com` *(opcional; se omitido, o Rails deriva dos headers do proxy)*

4. **Suba a stack e confirme a saúde:**

```bash
docker compose up -d --build
docker compose ps
curl http://localhost/up   # Deve retornar HTTP 200
```

Na primeira subida, o serviço `web` executa `./bin/rails db:prepare` automaticamente (criando as tabelas `primary`, `cache`, `queue` e `cable`) antes de liberar o tráfego para o `worker` e o `nginx`.

5. **Checklist de Produção Contínua:**
   - **HTTPS / TLS:** o [`config/nginx/app.conf`](config/nginx/app.conf) escuta HTTP na porta `80`; em produção, termine TLS à frente via Cloudflare Proxy, Caddy, Certbot ou Load Balancer.
   - **Backup do Banco:** `postgres_data` persiste no host Docker; configure snapshots ou `pg_dump` agendado (ou informe `DATABASE_URL` apontando para Postgres gerenciado).
   - **Retenção Automática:** ajuste `DATA_RETENTION_DAYS` (padrão `30` dias) para controlar a limpeza diária de eventos `SUCCESS`/`FAILED` pelo `DataRetentionJob`.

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
| `METRICS_AUTH_TOKEN` | Não | Bearer token para proteger `/metrics` (sem ele em produção, apenas IPs loopback/privados são permitidos). |
| `ALLOW_PRIVATE_NETWORK_CONNECTORS` | Não | Mantido `false` em produção; defina `true` apenas se conectores precisarem acessar rede privada interna. |
| `ALLOW_DEMO_SEED` / `API_BASE_URL` / `DEMO_SEED_PASSWORD` | Não | Permite rodar `db:seed` controlado em ambientes de demonstração pública. |

---

## Segurança Multi-Tenant, Confiabilidade & Observabilidade

- **Criptografia em repouso:** `ActiveRecord::Encryption` (AES-256-GCM) nas credenciais e tokens OAuth2 das integrações.
- **SSRF Guard (`OutboundUrlGuard`):** valida esquema HTTP(S) em todos os ambientes e bloqueia em produção endpoints locais, metadata de nuvem (`169.254.169.254`, `metadata.google.internal`), faixas IPv4/IPv6 privadas e DNS rebinding antes de qualquer requisição dos conectores ou webhooks de DLQ.
- **Retry exponencial & DLQ por conector:** integrações aceitam `max_retries` (`0..10`), `retry_backoff_seconds` (`1..3600`) e `dlq_webhook_url`; ao esgotar tentativas, o evento transiciona para `DEAD_LETTER` com trilha no `AuditLog` e notificação opcional de DLQ.
- **Observabilidade Prometheus (`GET /metrics`):** exporta formato `0.0.4` (`platform_up`, `platform_events_total`, `platform_integrations_total`, `platform_http_requests_total`, `platform_active_job_executions_total` e durações), protegido por `METRICS_AUTH_TOKEN` ou allowlist de rede privada em produção.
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

# Suíte RSpec completa (193+ specs · ~90% cobertura)
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rspec

# Atualizar OpenAPI/Swagger a partir dos specs Rswag
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rake rswag:specs:swaggerize
```

---

## Licença

Distribuído sob a licença **MIT**. Consulte [LICENSE](LICENSE).
