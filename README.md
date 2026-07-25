# Platform Integration

> Uma plataforma de integração **multi-tenant**, **event-driven** e **no-code** construída com Ruby on Rails 8, projetada para conectar sistemas externos (Salesforce, SAP, Webhooks) através de mapeamentos dinâmicos e um pipeline assíncrono robusto.

📐 Para diagramas técnicos detalhados, fluxos Mermaid e ADRs, veja [ARCHITECTURE.md](./ARCHITECTURE.md).

---

## 📋 Índice

- [Visão Geral](#-visão-geral)
- [Tech Stack](#-tech-stack)
- [Arquitetura](#-arquitetura)
- [Estrutura do Projeto](#-estrutura-do-projeto)
- [Modelos de Dados](#-modelos-de-dados)
- [Pipeline de Eventos](#-pipeline-de-eventos)
- [Autenticação](#-autenticação)
- [Serviços](#-serviços)
- [Jobs Assíncronos](#-jobs-assíncronos)
- [API Reference](#-api-reference)
- [Configuração & Setup](#-configuração--setup)
- [Testes](#-testes)
- [Variáveis de Ambiente](#-variáveis-de-ambiente)

---

## 🎯 Visão Geral

A **Platform Integration** é uma API REST que recebe eventos de sistemas externos via **API Key** e os roteia automaticamente para os destinos corretos (Salesforce CRM, SAP ERP, ou qualquer Webhook HTTP) através de mapeamentos de campos configuráveis — **sem necessidade de código customizado**.

### Fluxo de alto nível

```mermaid
graph LR
    EXT["Sistema Externo"] -->|"POST /api/v1/events\nX-API-KEY"| API["Platform Integration\n(Rails API)"]
    API -->|"perform_later"| SQ["Solid Queue"]
    SQ --> ME["MappingEngine"]
    ME --> SF["Salesforce\nConnector"]
    ME --> SAP["SAP ERP\nConnector"]
    ME --> WH["Webhook HTTP\nConnector"]
```

---

## 🛠 Tech Stack

| Camada | Tecnologia | Versão |
|--------|-----------|--------|
| **Framework** | Ruby on Rails (API mode) | `~> 8.1.3` |
| **Banco de Dados** | PostgreSQL + `pgcrypto` (UUIDs) | Latest |
| **Fila de Jobs** | Solid Queue (DB-backed, sem Redis para filas) | Bundled |
| **Cache** | Solid Cache | Bundled |
| **Autenticação** | Devise + devise-jwt (stateless JWT) | Latest |
| **Criptografia** | ActiveRecord::Encryption nativo (AES-256-GCM) | Rails 8 |
| **Documentação API** | Rswag (OpenAPI/Swagger) | Latest |
| **Testes** | RSpec Rails 7 | `~> 7.0` |
| **Segurança** | Brakeman + Bundler Audit | dev/test |
| **Deploy** | Kamal + Thruster | Latest |
| **Servidor** | Puma | `>= 5.0` |

---

## 🏗 Arquitetura

### Diagrama de Componentes

```mermaid
graph TB
    subgraph API["API Layer"]
        BC["BaseController\n(X-API-KEY)"] 
        EC["EventsController"]
        SC["SessionsController\n(JWT)"]
    end

    subgraph Services["Service Layer"]
        ME["MappingEngine"]
        ELM["EventLifecycleManager"]
        PE["PayloadExtractor"]
        DT["DataTransformer"]
        BASE["BaseConnector\n(Template Method)"]
        SFC["SalesforceConnector"]
        SAPC["SapConnector"]
        WAC["WebhookAdapterConnector"]
    end

    subgraph Jobs["Job Layer (Solid Queue)"]
        PEJ["ProcessEventJob"]
        PEPJ["PendingEventProcessorJob\n(cron 1min)"]
    end

    subgraph Data["Data Layer (PostgreSQL)"]
        CUST["customers"] --> PROJ["projects"]
        PROJ --> INTG["integrations"] --> MAP["mappings"]
        PROJ --> EVT["events"] --> JOB["jobs"]
        EVT --> EVTF["event_files"]
        AL["audit_logs"]
    end

    EC --> BC
    EC --> PEJ
    PEPJ --> PEJ
    PEJ --> ME
    ME --> PE & DT & ELM
    BASE --> SFC & SAPC & WAC
    ELM --> AL
```

### Padrões Arquiteturais

| Padrão | Aplicação |
|--------|----------|
| **Multi-Tenant** | Cada `Customer` isola seus dados. `Project` é a unidade de autenticação via API Key |
| **Event-Driven** | Eventos são recebidos e processados assincronamente via Solid Queue |
| **Template Method** | `BaseConnector` define o contrato; `SalesforceConnector`, `SapConnector` implementam `execute_delivery` |
| **No-Code Mapping** | `MappingEngine` + `DataTransformer` aplicam regras JSONB sem código Ruby adicional |
| **Stateless JWT** | Autenticação sem sessão; tokens revogados via `JwtDenylist` no banco |
| **Audit Trail** | `AuditLog` registra toda finalização de evento com rastreabilidade de customer/user |

---

## 📁 Estrutura do Projeto

```
plataform-integration/
├── app/
│   ├── controllers/
│   │   ├── application_controller.rb
│   │   └── api/v1/
│   │       ├── base_controller.rb          # Autenticação por X-API-KEY
│   │       ├── events_controller.rb        # Ingestão de eventos
│   │       └── auth/
│   │           └── sessions_controller.rb  # Login/Logout JWT
│   ├── models/
│   │   ├── customer.rb         # Tenant raiz
│   │   ├── user.rb             # Usuário admin com JWT
│   │   ├── project.rb          # Unidade de API Key
│   │   ├── integration.rb      # Configuração de sistema externo
│   │   ├── mapping.rb          # Regras JSONB de transformação
│   │   ├── event.rb            # Evento recebido (PENDING/SUCCESS/FAILED)
│   │   ├── job.rb              # Tentativa de execução do pipeline
│   │   ├── audit_log.rb        # Registro de auditoria
│   │   ├── event_file.rb       # Arquivos anexos ao evento (EventFile — Issue #6)
│   │   └── jwt_denylist.rb     # Denylist de tokens revogados
│   ├── services/
│   │   ├── base_connector.rb           # Contrato base (Template Method)
│   │   ├── salesforce_connector.rb     # Integração Salesforce REST
│   │   ├── sap_connector.rb            # Integração SAP OData + RFC
│   │   ├── webhook_adapter_connector.rb # Integração Webhook HTTP (BaseConnector)
│   │   ├── mapping_engine.rb           # Orquestra transformações
│   │   ├── payload_extractor.rb        # Extração por dot-notation
│   │   ├── data_transformer.rb         # Motor de transformações
│   │   ├── target_payload_validator.rb # Validação do payload de saída
│   │   └── event_lifecycle_manager.rb  # Finalização + Auditoria
│   └── jobs/
│       ├── process_event_job.rb            # Processa evento individual
│       └── pending_event_processor_job.rb  # Cron: reprocessa pendentes
├── config/
│   ├── routes.rb
│   ├── initializers/
│   │   ├── devise.rb                       # JWT + CustomFailureApp
│   │   ├── active_record_encryption.rb     # AES-256-GCM (Issue #7)
│   │   └── cors.rb                         # CORS (desativado por padrão)
│   ├── solid_queue.yml     # Workers e dispatchers
│   └── recurring.yml       # Jobs recorrentes (cron)
├── db/
│   └── schema.rb           # Schema PostgreSQL completo
├── spec/                   # Testes RSpec
│   ├── requests/           # Testes de integração da API
│   ├── services/           # Testes unitários dos serviços
│   └── jobs/               # Testes dos background jobs
└── swagger/v1/swagger.yaml # Documentação OpenAPI
```

---

## 🗃 Modelos de Dados

### Diagrama Entidade-Relacionamento

```mermaid
erDiagram
    CUSTOMER ||--o{ USER : "has many"
    CUSTOMER ||--o{ PROJECT : "has many"
    CUSTOMER ||--o{ AUDIT_LOG : "has many"
    PROJECT ||--o{ INTEGRATION : "has many"
    PROJECT ||--o{ EVENT : "has many"
    INTEGRATION ||--o{ MAPPING : "has many"
    EVENT ||--o{ JOB : "has many"
    EVENT ||--o{ EVENT_FILE : "has many"
    EVENT ||--o{ AUDIT_LOG : "has many"
    USER ||--o{ AUDIT_LOG : "optional"

    CUSTOMER {
        uuid id
        string name
        string slug
    }
    USER {
        uuid id
        uuid customer_id
        string email
    }
    PROJECT {
        uuid id
        uuid customer_id
        string api_key
    }
    INTEGRATION {
        uuid id
        uuid project_id
        string system_type
        text credentials_ciphertext
        boolean active
    }
    MAPPING {
        uuid id
        uuid integration_id
        string event_type
        jsonb rules
    }
    EVENT {
        uuid id
        uuid project_id
        string external_id
        string event_type
        jsonb payload
        string status
    }
    JOB {
        uuid id
        uuid event_id
        string status
        text error_message
    }
    EVENT_FILE {
        uuid id
        uuid event_id
        string file_name
        string storage_key
    }
    AUDIT_LOG {
        uuid id
        uuid customer_id
        uuid event_id
        uuid user_id
        string action
        jsonb details
    }

```

### Tabelas Principais

#### `customers`
| Coluna | Tipo | Descrição |
|--------|------|-----------|
| `id` | UUID | PK gerado via `pgcrypto` |
| `name` | string | Nome do tenant |
| `slug` | string (unique) | Identificador de URL do tenant |

#### `projects`
| Coluna | Tipo | Descrição |
|--------|------|-----------|
| `id` | UUID | PK |
| `customer_id` | UUID FK | Tenant dono do projeto |
| `name` | string | Nome do projeto |
| `api_key` | string (unique) | Chave de autenticação (36 chars, `has_secure_token`) |

#### `integrations`
| Coluna | Tipo | Descrição |
|--------|------|-----------|
| `id` | UUID | PK |
| `project_id` | UUID FK | Projeto pai |
| `name` | string | Nome da integração |
| `system_type` | string | `salesforce` / `sap` / `webhook` |
| `credentials_ciphertext` | text | Credenciais criptografadas **AES-256-GCM** via `ActiveRecord::Encryption` |
| `active` | boolean | Liga/desliga a integração |

> **Segurança (Issue #7):** As credenciais são criptografadas em repouso com AES-256-GCM nativo do Rails 8. O acesso via modelo usa o accessor `credentials` que encripta/decripta transparentemente. A coluna não é legível diretamente no banco sem as chaves `AR_ENCRYPTION_*`.

#### `events`
| Coluna | Tipo | Descrição |
|--------|------|-----------|
| `id` | UUID | PK |
| `project_id` | UUID FK | Projeto receptor |
| `external_id` | string | ID único no sistema de origem |
| `event_type` | string | Tipo de evento (ex: `order.created`) |
| `payload` | jsonb | Dados brutos do evento |
| `status` | string | `PENDING` / `SUCCESS` / `FAILED` |

> **Constraint:** `(project_id, external_id)` é `UNIQUE` — garante idempotência.

#### `mappings`
| Coluna | Tipo | Descrição |
|--------|------|-----------|
| `id` | UUID | PK |
| `integration_id` | UUID FK | Integração destino |
| `name` | string | Nome do mapeamento |
| `event_type` | string | Tipo de evento que aciona este mapeamento |
| `rules` | jsonb | Regras de transformação (ver formato abaixo) |

**Formato das Rules (JSONB):**
```json
{
  "target_object": "Lead",
  "fields": [
    { "source": "driver.name",  "target": "LastName",  "transform": "UPPERCASE" },
    { "source": "driver.email", "target": "Email",     "transform": null },
    { "source": "created_at",   "target": "EventDate", "transform": "FORMAT_DATE" }
  ],
  "required": ["LastName", "Email"],
  "types": { "Email": "string" },
  "max_lengths": { "LastName": 80 }
}
```

---

## ⚙️ Pipeline de Eventos

### Fases do Pipeline

```mermaid
sequenceDiagram
    participant C as Sistema Externo
    participant API as EventsController
    participant Q as Solid Queue
    participant J as ProcessEventJob
    participant ME as MappingEngine
    participant D as Dispatcher
    participant T as Sistema Destino

    C->>API: POST /api/v1/events (X-API-KEY)
    API->>API: authenticate_project!
    API->>API: event.save! (status=PENDING)
    API->>Q: ProcessEventJob.perform_later(event.id)
    API-->>C: 202 Accepted

    Note over Q,J: Processamento assíncrono
    Q->>J: perform(event_id)
    J->>ME: MappingEngine.new(event).execute!
    ME-->>J: [{mapping_id, payload}]
    loop Para cada output
        J->>BASE: for_integration(integration, payload, event)
        BASE->>BASE: execute_delivery (via subconector)
        BASE->>Target: HTTP POST / REST / OData
        Target-->>BASE: 2xx Success
        BASE-->>J: true
    end

    Note over J: Cron: a cada 1 min
    Q->>J: PendingEventProcessorJob.perform
    J->>J: Event.where(status=PENDING).find_each
    J->>Q: ProcessEventJob.perform_later(id)
```

### Transformações Suportadas

| Transform | Comportamento |
|-----------|--------------|
| `UPPERCASE` | `value.to_s.upcase` |
| `LOWERCASE` | `value.to_s.downcase` |
| `FORMAT_DATE` | Parse + `strftime("%Y-%m-%d")` |
| `truncate` | `value.to_s.truncate(limit)` |
| `to_i` / `integer` | `value.to_i` |
| `nil` / sem tipo | Passagem direta do valor |

---

## 🔐 Autenticação

### Dois Mecanismos Independentes

| Mecanismo | Usado em | Header |
|-----------|---------|--------|
| **JWT (Bearer)** | Portal Admin — Users | `Authorization: Bearer <token>` |
| **API Key** | Ingestão de eventos — Sistemas Externos | `X-API-KEY: <project_api_key>` |

### Fluxo JWT

```
POST /api/v1/auth/login  { email, password }
  ◄ 200 OK + Header: Authorization: Bearer <jwt_token>

  [Usar token nas requisições protegidas]

DELETE /api/v1/auth/logout
  Header: Authorization: Bearer <jwt_token>
  ◄ 200 OK  (token inserido na JwtDenylist)
```

**Configuração JWT:**
- Algoritmo: HS256 (HMAC com `secret_key_base`)
- Expiração: `1.day`
- Revogação: Denylist via tabela `jwt_denylist` no PostgreSQL

---

## 🔧 Serviços

### `EventLifecycleManager`
Finaliza o ciclo de um evento com **atomicidade transacional** — atualiza status + cria AuditLog em um único `transaction`.

```ruby
EventLifecycleManager.finalize!(event, "SUCCESS", message: "Processado com sucesso")
EventLifecycleManager.finalize!(event, "FAILED",  message: "Erro de conexão SAP")
```

### `MappingEngine`
Orquestra a transformação de payload para múltiplos destinos.

```ruby
results = MappingEngine.new(event).execute!
# => [{ mapping_id: "uuid", payload: { target_object: "Lead", data: {...} } }]
```

### `BaseConnector` (Template Method)
Subclasses implementam apenas `execute_delivery`. O base gerencia logs, erros e status.

```ruby
class MyConnector < BaseConnector
  protected
  def execute_delivery
    # lógica específica de integração
    "Sucesso: registro criado"
  end
end
```

### `SalesforceConnector`
- Autenticação OAuth2 (Client Credentials)
- Upsert via REST API (`/sobjects/:object/:external_id_field/:external_id`)
- Suporte a múltiplos objetos Salesforce (Lead, Contact, Opportunity, etc.)

### `SapConnector`
- **OData:** Handshake CSRF (`X-CSRF-Token: Fetch`) + POST com cookies de sessão
- **RFC:** Estrutura para execução via SAP NW RFC SDK nativo (mock em dev)

### `WebhookAdapterConnector`
- Herda de `BaseConnector` (Template Method), usufruindo da padronização de tratamento de erros e auditoria de jobs.
- Realiza HTTP POST genérico com timeout configurado (5s).
- Suporta autenticação via Bearer token recuperado das credenciais da integração.
- Utiliza a trait/mecanismo nativo do conector para reportar status e salvar o histórico de execuções de forma robusta.

---

## ⏱ Jobs Assíncronos

### Solid Queue Configuration

```yaml
# config/solid_queue.yml
development:
  workers:
    - queues: "*"
      threads: 3
      polling_interval: 0.1s

production:
  workers:
    - queues: "*"
      threads: 5
      polling_interval: 0.2s
```

### Jobs Recorrentes (cron)

```yaml
# config/recurring.yml
production:
  process_pending_events:
    class: PendingEventProcessorJob
    schedule: "every minute"

  clear_solid_queue_finished_jobs:
    command: "SolidQueue::Job.clear_finished_in_batches(sleep_between_batches: 0.3)"
    schedule: "every hour at minute 12"
```

---

## 📡 API Reference

### Autenticação Admin

| Método | Rota | Descrição | Auth |
|--------|------|-----------|------|
| `POST` | `/api/v1/auth/login` | Login com email/senha, retorna JWT | Nenhuma |
| `DELETE` | `/api/v1/auth/logout` | Revoga token JWT | Bearer JWT |

#### POST /api/v1/auth/login
```json
// Request
{ "user": { "email": "admin@example.com", "password": "secret123" } }

// Response 200
{ "message": "Login efetuado com sucesso.", "user": { "id": "...", "email": "...", "customer_id": "..." } }
// Header: Authorization: Bearer eyJhbGci...
```

### Eventos (Ingestão)

| Método | Rota | Descrição | Auth |
|--------|------|-----------|------|
| `POST` | `/api/v1/events` | Ingere um evento no pipeline | X-API-KEY |

#### POST /api/v1/events
```json
// Request
// Header: X-API-KEY: proj_abc123...
{
  "event": {
    "external_id": "ORD-98765",
    "event_type": "order.created",
    "payload": {
      "driver": { "name": "João Silva", "email": "joao@example.com" },
      "amount": 150.00
    }
  }
}

// Response 202 Accepted
{ "status": "PENDING", "message": "Evento recebido com sucesso e encaminhado para a fila de processamento." }

// Response 409 Conflict (idempotência)
{ "status": "DUPLICATE", "message": "Este external_id já foi processado anteriormente por este projeto." }
```

### Documentação Interativa
Acesse `/api-docs` para a interface Swagger UI completa.

---

## 🚀 Configuração & Setup

### Pré-requisitos

- Ruby `>= 3.3`
- PostgreSQL `>= 14`
- Bundler

### Instalação

```bash
# 1. Clonar e instalar dependências
git clone <repo-url>
cd plataform-integration
bundle install

# 2. Configurar banco de dados
cp config/database.yml.example config/database.yml  # Ajuste suas credenciais
bin/rails db:create db:migrate

# 3. Configurar credenciais Rails
bin/rails credentials:edit  # Adicione secret_key_base se necessário

# 4. Iniciar servidor + Solid Queue
bin/rails server
bin/jobs start  # Em outro terminal
```

### Docker / Kamal

O projeto já inclui `config/deploy.yml` configurado para deploy via Kamal.

```bash
kamal setup    # Primeira vez
kamal deploy   # Deploy subsequente
```

---

## 🧪 Testes

```bash
# Todos os testes
bundle exec rspec

# Apenas services
bundle exec rspec spec/services/

# Apenas requests (integração)
bundle exec rspec spec/requests/

# Com cobertura de código
bundle exec rspec --format documentation

# Segurança
bundle exec brakeman -q
bundle exec bundler-audit check --update
```

### Cobertura de Testes

| Área | Specs |
|------|-------|
| Controllers (requests) | `events_spec.rb`, `sessions_spec.rb` |
| Services | `mapping_engine_spec.rb`, `event_lifecycle_manager_spec.rb`, `payload_extractor_spec.rb`, `data_transformer_spec.rb`, `target_payload_validator_spec.rb`, `base_connector_spec.rb`, `salesforce_connector_spec.rb`, `sap_connector_spec.rb`, `webhook_dispatcher_spec.rb` |
| Jobs | `process_event_job_spec.rb`, `pending_event_processor_job_spec.rb` |

---

## 🐳 Como Rodar em Desenvolvimento

Para rodar todo o ecossistema de desenvolvimento (Rails API, Worker Solid Queue, PostgreSQL e pgAdmin) com um único comando, utilize o Docker Compose.

### 1. Inicializar o Ambiente
Certifique-se de que o Docker esteja rodando e execute:
```bash
docker compose up -d --build
```
> 💡 **Nota:** O container do servidor Rails executa automaticamente as migrações e preparação do banco (`bin/rails db:prepare`) ao inicializar.

### 2. Testar o Pipeline Ponta a Ponta (E2E)
Criamos um script interativo de teste E2E simples que insere massa de teste no banco de dados, realiza uma chamada REST real de ingestão de evento na API local, aguarda o processamento do Solid Queue e valida o histórico de auditoria:
```bash
docker compose exec web bin/rails runner bin/test_e2e_pipeline.rb
```

### 3. Teste de Carga E2E
Para testar a concorrência sob carga (incluindo as três esteiras: Webhook, Salesforce e SAP), execute o script de estresse e performance:
```bash
# Executa 500 requisições com concorrência de 20 threads paralelas
docker compose exec web bin/rails runner /rails/load_test_e2e.rb 500 20
```
> ⚠️ **Nota:** Erros HTTP 429 durante o teste de carga de 500 requisições são normais e esperados devido à limitação de taxa (Rack::Attack) ativada em ambiente de desenvolvimento.

---

## 🔑 Variáveis de Ambiente

| Variável | Descrição | Obrigatória |
|----------|-----------|-------------|
| `DATABASE_URL` | URL de conexão PostgreSQL | ✅ Produção |
| `RAILS_MASTER_KEY` | Chave para decriptar `credentials.yml.enc` | ✅ |
| `SECRET_KEY_BASE` | Chave base do Rails (JWT + cookies) | ✅ CI/CD |
| `AR_ENCRYPTION_PRIMARY_KEY` | Chave primária AES-256-GCM (credentials) | ✅ Produção |
| `AR_ENCRYPTION_DETERMINISTIC_KEY` | Chave determinística para buscas encriptadas | ✅ Produção |
| `AR_ENCRYPTION_KEY_DERIVATION_SALT` | Salt de derivação de chave | ✅ Produção |
| `JOB_CONCURRENCY` | Número de processos do Solid Queue (default: 1) | ❌ |
| `RAILS_MAX_THREADS` | Threads do Puma (default: 3) | ❌ |
| `RAILS_ENV` | Ambiente (`development`/`test`/`production`) | ✅ |

> 🔐 **Segurança (Issue #7):** Credenciais de integrações (Salesforce, SAP, Webhook) são armazenadas com **criptografia real AES-256-GCM** via `ActiveRecord::Encryption` nativo do Rails 8. Gere as chaves com `bundle exec rails db:encryption:init` e adicione-as como Secrets no GitHub Actions.

---

## 🏗 Decisões de Arquitetura

| Decisão | Alternativa Considerada | Motivo da Escolha |
|---------|------------------------|------------------|
| Solid Queue | Sidekiq + Redis | Menor complexidade operacional; sem Redis adicional |
| JWT Denylist no DB | Redis Blacklist | Consistência com o banco existente; sem infra extra |
| UUIDs como PK | Auto-increment Integer | Segurança (não sequenciais), multi-tenant safety |
| **AR::Encryption p/ credentials** | attr_encrypted / AWS KMS | Nativo no Rails 8, zero dependências externas, AES-256-GCM |
| JSONB para payload | BLOB / texto | Consultas, indexação GIN, e transformações diretas no DB |
| Template Method (BaseConnector) | Strategy Pattern | Hierarquia clara; connectors são variações do mesmo protocolo |
| EventFile (antes File) | Manter nome original | Evita colisão com classe nativa `::File` do Ruby (Issue #6) |

---

## 📄 Licença

Este projeto está sob a licença MIT. Consulte o arquivo `LICENSE` para detalhes.
