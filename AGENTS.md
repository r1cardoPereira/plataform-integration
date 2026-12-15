# AGENTS.md — Platform Integration

Guia operacional para agentes de IA atuando no repositório **Platform Integration**.

## 1. Visão Geral

API REST **multi-tenant**, **event-driven** e **no-code** em **Ruby 3.3.14** + **Rails 8.1 (`--api`)**.

Fluxo principal:
1. Recebe eventos externos via `X-API-KEY` (`POST /api/v1/events`) com idempotência por `(project_id, external_id)`.
2. Enfileira processamento assíncrono no **Solid Queue** (`ProcessEventJob`).
3. Aplica regras JSONB dinâmicas via `MappingEngine` e despacha para conectores externos (**Salesforce**, **SAP OData/RFC**, **Webhook HTTP**).
4. Finaliza o ciclo com auditoria transacional (`EventLifecycleManager` -> `AuditLog`).

Documentação complementar no repositório:
- Visão funcional e setup: [README.md](./README.md)
- Topologia, OAuth e esteira CI/CD: [ARCHITECTURE.md](./ARCHITECTURE.md)
- Design system (frontend consumidor): [DESIGN.md](./DESIGN.md)
- Guia de integração e decisões arquiteturais: `docs/integration_guide.md` e `docs/decisions/` (ADRs)

---

## 2. Stack Tecnológica

- **Runtime & Web:** Ruby `3.3.14`, Rails `~> 8.1.3` (`--api`), Puma + Thruster.
- **Banco de Dados:** PostgreSQL com `pgcrypto` e `uuid-ossp` (PKs `uuid` em todas as tabelas de domínio; payloads e regras em `jsonb` com índice GIN).
- **Filas, Cache & Rate Limit:** Solid Queue (DB-backed, sem Redis para filas), Solid Cache, Solid Cable e Redis 7 em produção para cache e `Rack::Attack`.
- **Autenticação & Autorização:**
  - **Ingestão externa:** Header `X-API-KEY` por `Project` (`Api::V1::BaseController`).
  - **Painel Admin:** `Devise` + `devise-jwt` (HS256, header `Authorization: Bearer <token>`, revogação via `jwt_denylist`) + `OmniAuth` (`google_oauth2`, `github`) em `Api::V1::AdminBaseController`.
  - **Roles (`User#role`):** `regular` (`0`), `admin_customer` (`1`), `master_admin` (`2`).
- **Segurança:** `ActiveRecord::Encryption` (AES-256-GCM em `Integration`: `credentials_ciphertext`, `oauth_client_secret`, `oauth_access_token`, `oauth_refresh_token`), `rack-attack`, `rack-cors` (`CORS_ORIGINS`), `brakeman`, `bundler-audit`.
- **Qualidade & Docs API:** RSpec Rails 7 (`spec/`), WebMock, SimpleCov, Rswag (`swagger/v1/swagger.yaml` montado em `/api-docs`), RuboCop (`rubocop-rails-omakase`).
- **Infra & Deploy:** Docker Compose (`web`, `worker`, `redis`, `nginx`), GitHub Actions CI/CD (`.github/workflows/ci.yml` e `deploy.yml`) com GHCR + AWS Lightsail via OIDC + AWS Secrets Manager (*Zero-Disk-Secrets*, sem `.env` em disco em produção) e suporte a Kamal (`config/deploy.yml`).

---

## 3. Comandos Essenciais

> Sempre que `rtk` estiver disponível no shell, prefixar comandos com `rtk` (ex.: `rtk git status`, `rtk bundle exec rspec`).

Modos de execução: Ruby `3.3.14` local via `bundle exec` / `bin/*`, **ou** via container Docker (`docker compose exec web ...`) quando Ruby não estiver instalado no host.

```bash
# Subir ecossistema completo (API, worker Solid Queue, Redis, Nginx)
docker compose up -d --build

# Servidor e worker localmente
bin/rails server
bin/jobs start                 # ou: bin/rails solid_queue:start

# Banco de dados
bin/rails db:prepare
bin/rails db:migrate

# Testes (suíte oficial CI)
rtk bundle exec rspec
# Ou via Docker:
docker compose exec web bundle exec rspec
# Por escopo:
rtk bundle exec rspec spec/services/
rtk bundle exec rspec spec/requests/
rtk bundle exec rspec spec/jobs/

# Linter (Rails Omakase)
rtk bin/rubocop

# Segurança estática e auditoria de gems (executar sempre antes de abrir PR)
bin/audit
rtk bin/brakeman --no-pager
rtk bin/bundler-audit check --update

# Atualizar especificação OpenAPI/Swagger a partir dos specs Rswag
rtk bundle exec rake rswag:specs:swaggerize

# Pipeline E2E em desenvolvimento
docker compose exec web bin/rails runner bin/test_e2e_pipeline.rb
```

---

## 4. Arquitetura & Convenções do Domínio

### `app/controllers/api/v1/` — Controllers Finos
Responsáveis apenas por HTTP, autenticação, paginação e serialização JSON:
- `BaseController`: autentica `current_project` via header `X-API-KEY`.
- `AdminBaseController`: autentica `current_user` via JWT, exige `require_onboarding_complete!` (`customer_id.present?`), expõe `current_customer` e `require_master_admin!`.
- `EventsController`: unifica `POST /api/v1/events` (`X-API-KEY`) e `GET /index`, `GET /show`, `POST /:id/retry` (JWT + checagem de `JwtDenylist`).

### `app/services/` — Regras de Negócio
Toda lógica de negócio vive aqui:
- **Pipeline de transformação:** `MappingEngine` -> `PayloadExtractor` -> `DataTransformer` -> `TargetPayloadValidator`.
- **Ciclo de vida e auditoria:** `EventLifecycleManager.finalize!(event, status, message:)` atualiza `Event` e grava `AuditLog` dentro da mesma transação.
- **Conectores (Template Method):** novos conectores devem herdar de `BaseConnector` e implementar apenas `protected def execute_delivery` (exemplos: `SalesforceConnector`, `SapConnector`, `WebhookAdapterConnector`). `BaseConnector#deliver!` gerencia status de `Job` (`running` -> `success` / `failed`) e trata falhas de rede. Credenciais decriptadas são lidas via `integration.credentials` (ou helper `credentials` do conector).
- **Auth & Tenant:** `OnboardingService`, `UserProvisioner`, `Oauth::TokenRefreshService`.

### `app/jobs/` — Processamento Assíncrono (Solid Queue)
- `ProcessEventJob`: executa transição atômica `Event.where(id: event_id, status: "PENDING").update_all(status: "PROCESSING")` para evitar processamento paralelo duplicado.
- `PendingEventProcessorJob`: cron a cada minuto (`config/recurring.yml`) para reprocessar eventos pendentes.

### `app/models/` — Modelos & Multi-Tenancy
- **Hierarquia:** `Customer` -> `Project` -> `Integration` -> `Mapping`, e `Project` -> `Event` -> `Job` / `EventFile` / `AuditLog`.
- **Idempotência:** garantida por índice único `(project_id, external_id)` em `events` (retorna `409 Conflict` ao capturar `ActiveRecord::RecordNotUnique`).
- **Convenção de nome:** usar `EventFile` (nunca criar model/classe `File` para não colidir com `::File` do Ruby).

---

## 5. Padrões de Código, Segurança & Anti-Overengineering

1. **SoC Estrito (Controller vs Service):** controllers nunca contêm regras de negócio, transformações de payload ou chamadas HTTP externas.
2. **Isolamento Multi-Tenant Inegociável:** toda query autenticada via JWT deve filtrar explicitamente pelo tenant (`current_user.customer_id` / `current_customer`), exceto rotas protegidas por `require_master_admin!`. Nunca buscar registros apenas por `params[:id]` sem escopo do tenant.
3. **Modularidade & Filosofia Ponytail (YAGNI):**
   - Manter arquivos enxutos (< ~200 linhas) e métodos curtos, coesos e focados.
   - Antes de criar código novo: checar YAGNI -> reusar serviços existentes -> stdlib Ruby/ActiveSupport -> gems já declaradas no `Gemfile` -> menor implementação possível. Não adicionar novas gems sem necessidade estrita.
4. **Estilo & Idioma:**
   - Seguir `rubocop-rails-omakase` (`.rubocop.yml`).
   - Comentários, docstrings YARD (`@param`, `@return`, `@raise`) e mensagens de resposta/erro em **pt-BR**.
   - Respostas conversacionais no chat devem ser curtas e diretas (fatos e números primeiro).
5. **Segurança & Segredos:**
   - Nunca hardcodar segredos, tokens, chaves de API ou URLs sensíveis. Usar variáveis de ambiente (`.env` apenas em dev/test, ignorado no Git).
   - Token JWT trafega exclusivamente no header `Authorization: Bearer <token>` — nunca retornar o token no corpo JSON (ADR-010).
   - Logs em container dependem de `$stdout.sync = true` em `config/boot.rb` (ADR-011) — não remover.
   - **Regra de Ouro de Hubs IA:** pastas `*-hub/`, `projeto-*` e `.agents/` são memória local de IA. **Nunca commitar** no repositório remoto e manter sempre no `.gitignore`.

---

## 6. Testes, CI e Pull Requests

- **Suíte Oficial:** RSpec em `spec/` (ignorar `test/` Minitest residual do scaffold ao criar novos testes).
- **Testes Obrigatórios (Padrão AAA — Arrange, Act, Assert):**
  - Toda alteração em service, model, job ou controller requer specs correspondentes.
  - Criar registros diretamente via ActiveRecord nos specs (o projeto não utiliza FactoryBot).
  - Bloquear e mockar chamadas HTTP externas com `WebMock` (`stub_request`).
  - Validar enfileiramento de jobs com `ActiveJob::TestHelper` (`have_enqueued_job`).
- **Limites de PR:** máximo de **400 linhas alteradas** e **10 arquivos** por PR. Dividir entregas maiores em PRs incrementais.
- **Checklist antes de finalizar ou commitar:**
  1. `rtk bin/rubocop` sem ofensas.
  2. `rtk bundle exec rspec` 100% verde.
  3. `rtk bin/brakeman --no-pager` e `rtk bin/bundler-audit` sem alertas.
  4. `rtk git status` limpo de arquivos `.env`, `.key`, hubs (`*-hub/`, `projeto-*`) ou temporários.
