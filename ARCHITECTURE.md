# Architecture — Platform Integration

> Documentação técnica detalhada da arquitetura da plataforma, com diagramas de componentes, fluxos de dados, modelo de domínio e decisões de design.

---

## Índice

1. [Visão Sistêmica](#1-visão-sistêmica)
2. [Diagrama de Componentes](#2-diagrama-de-componentes)
3. [Modelo de Domínio (ER)](#3-modelo-de-domínio-er)
4. [Pipeline de Eventos — Fluxo Completo](#4-pipeline-de-eventos--fluxo-completo)
5. [Fluxo de Autenticação](#5-fluxo-de-autenticação)
6. [Arquitetura de Serviços (Service Layer)](#6-arquitetura-de-serviços-service-layer)
7. [Arquitetura de Jobs (Solid Queue)](#7-arquitetura-de-jobs-solid-queue)
8. [Fluxo do MappingEngine](#8-fluxo-do-mappingengine)
9. [Hierarquia de Conectores](#9-hierarquia-de-conectores)
10. [Modelo Multi-Tenant](#10-modelo-multi-tenant)
11. [Decisões de Arquitetura (ADRs)](#11-decisões-de-arquitetura-adrs)

---

## 1. Visão Sistêmica

Visão de alto nível dos atores, fronteiras e sistemas externos que interagem com a plataforma.

```mermaid
graph TB
    subgraph External["Sistemas Externos (Origens)"]
        ERP["ERP / CRM Origem"]
        APP["Aplicação Cliente"]
        SCRIPT["Script / Automação"]
    end

    subgraph Platform["Platform Integration (Rails API)"]
        direction TB
        INGEST["Ingestão de Eventos\nPOST /api/v1/events"]
        QUEUE["Solid Queue\n(Background Jobs)"]
        ENGINE["MappingEngine\n+ DataTransformer"]
        CONNECTORS["Conectores"]
    end

    subgraph Destinations["Sistemas Destino"]
        SF["Salesforce CRM\nREST API"]
        SAP["SAP ERP\nOData / RFC"]
        WH["Webhook HTTP\nGenérico"]
    end

    subgraph Admin["Portal Admin (Futuro)"]
        PORTAL["Frontend Admin"]
        AUTH["Auth JWT\nDevise + JwtDenylist"]
    end

    ERP -->|"X-API-KEY\nHTTP POST"| INGEST
    APP -->|"X-API-KEY\nHTTP POST"| INGEST
    SCRIPT -->|"X-API-KEY\nHTTP POST"| INGEST

    INGEST --> QUEUE
    QUEUE --> ENGINE
    ENGINE --> CONNECTORS

    CONNECTORS -->|"REST OAuth2"| SF
    CONNECTORS -->|"OData + CSRF"| SAP
    CONNECTORS -->|"HTTP POST"| WH

    PORTAL -->|"JWT Bearer"| AUTH
    AUTH --> INGEST
```

---

## 2. Diagrama de Componentes

Componentes internos da plataforma e suas dependências.

```mermaid
graph LR
    subgraph Controllers["API Layer"]
        BC["BaseController\n(X-API-KEY auth)"]
        EC["EventsController\n(create)"]
        SC["SessionsController\n(login/logout)"]
    end

    subgraph Services["Service Layer"]
        ELM["EventLifecycleManager\n(finalize! + AuditLog)"]
        ME["MappingEngine\n(orquestrador)"]
        PE["PayloadExtractor\n(dot-notation)"]
        DT["DataTransformer\n(UPPERCASE/DATE/etc)"]
        TPV["TargetPayloadValidator\n(required/types/lengths)"]
        BASE["BaseConnector\n(Template Method)"]
        SFC["SalesforceConnector"]
        SAPC["SapConnector"]
        WAC["WebhookAdapterConnector"]
    end

    subgraph Jobs["Job Layer (Solid Queue)"]
        PEJ["ProcessEventJob\n(por evento)"]
        PEPJ["PendingEventProcessorJob\n(cron 1min)"]
    end

    subgraph Models["Domain Models"]
        USR["User"]
        CUST["Customer"]
        PROJ["Project"]
        INTG["Integration\n(credentials cifradas)"] 
        MAP["Mapping"]
        EVT["Event"]
        JOB["Job"]
        EVTF["EventFile"]
        AL["AuditLog"]
    end

    EC --> BC
    EC --> PEJ
    PEJ --> ME
    PEPJ --> PEJ

    ME --> PE
    ME --> DT
    ME --> TPV
    ME --> ELM

    BASE --> SFC
    BASE --> SAPC
    BASE --> WAC

    ELM --> AL
    ELM --> EVT

    ME --> EVT
    ME --> MAP
    MAP --> INTG
    INTG --> PROJ
    PROJ --> CUST
    USR --> CUST
```

---

## 3. Modelo de Domínio (ER)

```mermaid
erDiagram
    CUSTOMER {
        uuid id PK
        string name
        string slug UK
        datetime created_at
        datetime updated_at
    }

    USER {
        uuid id PK
        uuid customer_id FK
        string email UK
        string encrypted_password
        string reset_password_token UK
        datetime created_at
        datetime updated_at
    }

    PROJECT {
        uuid id PK
        uuid customer_id FK
        string name
        string api_key UK
        datetime created_at
        datetime updated_at
    }

    INTEGRATION {
        uuid id PK
        uuid project_id FK
        string name
        string system_type
        text credentials_ciphertext
        boolean active
        datetime created_at
        datetime updated_at
    }

    MAPPING {
        uuid id PK
        uuid integration_id FK
        string name
        string event_type
        jsonb rules
        datetime created_at
        datetime updated_at
    }

    EVENT {
        uuid id PK
        uuid project_id FK
        string external_id
        string event_type
        jsonb payload
        string status
        datetime created_at
        datetime updated_at
    }

    JOB {
        uuid id PK
        uuid event_id FK
        string status
        text error_message
        datetime created_at
        datetime updated_at
    }

    EVENT_FILE {
        uuid id PK
        uuid event_id FK
        string file_name
        string storage_key
        datetime created_at
        datetime updated_at
    }

    AUDIT_LOG {
        uuid id PK
        uuid customer_id FK
        uuid event_id FK
        uuid user_id FK
        string action
        jsonb details
        datetime created_at
        datetime updated_at
    }

    JWT_DENYLIST {
        bigint id PK
        string jti UK
        datetime exp
    }

    CUSTOMER ||--o{ USER : "has many"
    CUSTOMER ||--o{ PROJECT : "has many"
    CUSTOMER ||--o{ AUDIT_LOG : "has many"
    PROJECT ||--o{ INTEGRATION : "has many"
    PROJECT ||--o{ EVENT : "has many"
    INTEGRATION ||--o{ MAPPING : "has many"
    EVENT ||--o{ JOB : "has many"
    EVENT ||--o{ EVENT_FILE : "has many"
    EVENT ||--o{ AUDIT_LOG : "has many"
    USER ||--o{ AUDIT_LOG : "has many (optional)"
```

---

## 4. Pipeline de Eventos — Fluxo Completo

O ciclo de vida completo de um evento desde a ingestão até a entrega.

```mermaid
sequenceDiagram
    participant Client as Sistema Externo
    participant API as EventsController
    participant Auth as BaseController
    participant DB as PostgreSQL
    participant Queue as Solid Queue
    participant Job as ProcessEventJob
    participant Engine as MappingEngine
    participant Extractor as PayloadExtractor
    participant Transformer as DataTransformer
    participant Validator as TargetPayloadValidator
    participant BaseConn as BaseConnector
    participant Target as Sistema Destino
    participant Lifecycle as EventLifecycleManager
    participant Audit as AuditLog

    Client->>API: POST /api/v1/events (X-API-KEY)
    API->>Auth: authenticate_project!
    Auth->>DB: Project.find_by(api_key)
    DB-->>Auth: Project encontrado
    Auth-->>API: current_project setado

    API->>DB: event = project.events.new(params)
    Note over DB: status = PENDING (default)
    DB-->>API: Event salvo (UUID gerado)

    API->>Queue: ProcessEventJob.perform_later(event.id)
    Queue-->>API: Job enfileirado
    API-->>Client: 202 Accepted { status: PENDING }

    Note over Queue,Job: (Assíncrono — Solid Queue Worker)

    Queue->>Job: perform(event_id)
    Job->>DB: Event.where(id: event_id, status: 'PENDING').update_all(status: 'PROCESSING')
    Note over Job,DB: Lock Atômico: se retorno for 1, prossegue; senão, aborta.

    Job->>Engine: MappingEngine.new(event).execute!
    Engine->>DB: Busca Mappings por (project_id + event_type + active)

    alt Nenhum Mapping encontrado
        Engine->>DB: event.update!(status: SUCCESS)
        Engine-->>Job: [] (array vazio)
    else Mappings encontrados
        loop Para cada Mapping
            Engine->>Extractor: extract_value_by_path(source)
            Extractor-->>Engine: raw_value

            Engine->>Transformer: apply_transformation(value, type)
            Transformer-->>Engine: transformed_value

            Engine->>Validator: validate!(payload, rules)
            Validator-->>Engine: true / errors

            Engine->>DB: Job.create!(status: success)
            Engine-->>Job: { mapping_id, payload }
        end

        Engine->>DB: event.update!(status: SUCCESS)

        loop Para cada mapping_id + payload
            Job->>BaseConn: for_integration(integration, payload, event)
            BaseConn->>DB: Job.create!(status: running)
            BaseConn->>Target: HTTP/REST/OData Request

            alt Resposta Sucesso (2xx)
                Target-->>BaseConn: Response 2xx
                BaseConn->>DB: job.update!(status: success)
            else Resposta erro
                Target-->>BaseConn: 4xx / 5xx / Timeout
                BaseConn->>DB: job.update!(status: failed, error_message)
            end
        end
    end

    Job->>Lifecycle: EventLifecycleManager.finalize!(event, status)
    Lifecycle->>DB: AuditLog.create!(event_id, customer_id, action, details)
    Lifecycle-->>Job: true
```

---

## 5. Fluxo de Autenticação

Dois mecanismos independentes: JWT para admin e API Key para ingestão.

```mermaid
sequenceDiagram
    participant Admin as Usuário Admin
    participant API as Sessions Controller
    participant Devise as Devise + JWT
    participant DB as PostgreSQL (jwt_denylist)
    participant Client as Sistema Externo
    participant Base as BaseController

    rect rgb(20, 40, 80)
        Note over Admin,DB: Fluxo JWT (Admin)

        Admin->>API: POST /api/v1/auth/login { email, password }
        API->>Devise: authenticate_user!
        Devise->>DB: User.find_by(email) + bcrypt verify
        DB-->>Devise: User válido
        Devise-->>API: token JWT gerado
        API-->>Admin: 200 OK + Header: Authorization Bearer <token>

        Admin->>API: DELETE /api/v1/auth/logout (Bearer token)
        API->>Devise: revoke token
        Devise->>DB: INSERT INTO jwt_denylist (jti, exp)
        Devise-->>API: token revogado
        API-->>Admin: 200 OK
    end

    rect rgb(20, 60, 40)
        Note over Client,Base: Fluxo API Key (Ingestão)

        Client->>Base: POST /api/v1/events (X-API-KEY: proj_abc123)
        Base->>DB: Project.find_by(api_key: proj_abc123)

        alt API Key válida
            DB-->>Base: Project encontrado
            Base-->>Base: @current_project = project
            Note over Base: Requisição autorizada, continua
        else API Key inválida ou ausente
            DB-->>Base: nil
            Base-->>Client: 401 Unauthorized
        end
    end
```

---

## 6. Arquitetura de Serviços (Service Layer)

```mermaid
graph TD
    subgraph Orchestration["Orquestração"]
        ME["MappingEngine\nexecute!"]
    end

    subgraph Extraction["Extração de Dados"]
        PE["PayloadExtractor\nvalue_at(dot.path)\nextract_by_rules(rules)"]
    end

    subgraph Transformation["Transformação"]
        DT["DataTransformer\napply(value, type)\nUPPERCASE / LOWERCASE\nFORMAT_DATE / truncate / to_i"]
    end

    subgraph Validation["Validação de Saída"]
        TPV["TargetPayloadValidator\nvalidate!\nrequired fields\ndata types\nmax lengths"]
    end

    subgraph Delivery["Entrega"]
        BASE["BaseConnector\ndeliver!\nhandle_success\nhandle_failure"]
        SFC["SalesforceConnector\nexecute_delivery\nOAuth2 + REST upsert"]
        SAPC["SapConnector\nexecute_delivery\nOData CSRF\nRFC mock"]
        WD["WebhookDispatcher\ndispatch!\nHTTP POST genérico"]
    end

    subgraph Lifecycle["Ciclo de Vida"]
        ELM["EventLifecycleManager\nfinalize!(event, status)\ntransaction:\n  event.update!\n  AuditLog.create!"]
    end

    ME --> PE
    ME --> DT
    ME --> TPV
    ME --> WD
    ME --> ELM

    BASE --> SFC
    BASE --> SAPC

    style BASE fill:#2d4a6e,color:#fff
    style ME fill:#2d6e4a,color:#fff
    style ELM fill:#6e2d4a,color:#fff
```

---

## 7. Arquitetura de Jobs (Solid Queue)

```mermaid
graph LR
    subgraph Trigger["Gatilhos"]
        HTTP["POST /api/v1/events\n(síncrono)"]
        CRON["Cron: every minute\n(recurring.yml)"]
    end

    subgraph Queue["Solid Queue (PostgreSQL-backed)"]
        direction TB
        RQ["solid_queue_ready_executions"]
        CQ["solid_queue_claimed_executions"]
        FQ["solid_queue_failed_executions"]
        SCH["solid_queue_scheduled_executions"]
        REC["solid_queue_recurring_tasks"]
    end

    subgraph Workers["Workers"]
        W1["Worker Thread 1"]
        W2["Worker Thread 2"]
        W3["Worker Thread 3"]
    end

    subgraph Jobs["Jobs"]
        PEJ["ProcessEventJob\nperform(event_id)"]
        PEPJ["PendingEventProcessorJob\nperform()"]
    end

    subgraph Maintenance["Manutenção (Cron hourly)"]
        CLR["clear_finished_in_batches\nSolidQueue::Job cleanup"]
    end

    HTTP -->|"perform_later(event_id)"| RQ
    CRON -->|"every 1 min"| PEPJ
    PEPJ -->|"perform_later(event.id)\npara cada PENDING"| RQ

    RQ --> W1
    RQ --> W2
    RQ --> W3

    W1 --> PEJ
    W2 --> PEJ
    W3 --> PEJ

    PEJ -->|"falha"| FQ
    PEJ -->|"em execução"| CQ

    REC --> CLR
```

---

## 8. Fluxo do MappingEngine

Detalhamento interno do motor de mapeamento e transformação.

```mermaid
flowchart TD
    START([ProcessEventJob chama\nMappingEngine.new event .execute!])

    QUERY["Busca Mappings:\nMapping.joins(:integration)\n.where(project_id, active: true)\n.where(event_type)"]

    EMPTY{Mappings\nencontrados?}

    WO["event.update!(status: SUCCESS)\nReturn []"]

    LOOP_START([Para cada Mapping])

    EXTRACT["PayloadExtractor:\nextract_value_by_path(rule.source)\nEx: 'driver.name' → dig('driver','name')"]

    TRANSFORM["DataTransformer.apply(value, type)\nUPPERCASE → .upcase\nLOWERCASE → .downcase\nFORMAT_DATE → DateTime.parse + strftime\ntruncate → .truncate(limit)\nnil → passagem direta"]

    BUILD["Monta target_payload:\n{ target_object: 'Lead',\n  data: { LastName: 'SILVA', ... } }"]

    JOB_LOG["event.jobs.create!(status: 'success')"]

    COLLECT["processed_outputs << { mapping_id, payload }"]

    MORE{Mais\nMappings?}

    UPDATE["event.update!(status: SUCCESS)"]

    RETURN([Retorna processed_outputs\npara ProcessEventJob])

    ERROR([StandardError capturado])
    FAIL["event.update!(status: FAILED)\nevent.jobs.create!(status: 'failed', error_message)\nraise e"]

    START --> QUERY
    QUERY --> EMPTY
    EMPTY -->|Não| WO
    EMPTY -->|Sim| LOOP_START
    LOOP_START --> EXTRACT
    EXTRACT --> TRANSFORM
    TRANSFORM --> BUILD
    BUILD --> JOB_LOG
    JOB_LOG --> COLLECT
    COLLECT --> MORE
    MORE -->|Sim| LOOP_START
    MORE -->|Não| UPDATE
    UPDATE --> RETURN

    LOOP_START -.->|Exception| ERROR
    ERROR --> FAIL
```

---

## 9. Hierarquia de Conectores

Padrão Template Method aplicado à camada de entrega.

```mermaid
classDiagram
    class BaseConnector {
        +integration: Integration
        +payload: Hash
        +job_log: Job
        +deliver!()
        #execute_delivery()* NotImplementedError
        #credentials() Hash
        -handle_success(message)
        -handle_failure(error_message)
    }

    class SalesforceConnector {
        #execute_delivery()
        -authenticate_with_salesforce()
        -upsert_record(token, instance_url)
        -build_upsert_url(instance_url, object, field, value)
    }

    class SapConnector {
        #execute_delivery()
        -execute_odata_delivery()
        -execute_rfc_delivery()
        -fetch_sap_csrf_token(base_url, user, pass)
    }

    class WebhookDispatcher {
        +mapping: Mapping
        +integration: Integration
        +event: Event
        +payload: Hash
        +dispatch!()
    }

    BaseConnector <|-- SalesforceConnector : herda
    BaseConnector <|-- SapConnector : herda

    note for BaseConnector "Template Method:\ndeliver! chama execute_delivery\nque é implementado\npelas subclasses"
    note for WebhookDispatcher "Independente do BaseConnector.\nRecebe 'event' explicitamente\nno construtor (Issue #5 fix)"
```

---

## 10. Modelo Multi-Tenant

Como o isolamento de dados por tenant é garantido.

```mermaid
graph TD
    subgraph TenantA["Tenant A (Customer: Acme Corp)"]
        UA["User: admin@acme.com"]
        PA["Project: Acme ERP\napi_key: acme_xyz"]
        IA["Integration: Salesforce Prod"]
        MA["Mapping: order.created → Lead"]
        EA["Events: ORD-001, ORD-002"]
    end

    subgraph TenantB["Tenant B (Customer: Beta Co)"]
        UB["User: admin@beta.com"]
        PB["Project: Beta CRM\napi_key: beta_abc"]
        IB["Integration: SAP Production"]
        MB["Mapping: invoice.paid → FI_DOC"]
        EB["Events: INV-100, INV-101"]
    end

    subgraph Isolation["Camadas de Isolamento"]
        L1["1. API Key por Project\n(X-API-KEY identifica o tenant)"]
        L2["2. FK customer_id em AuditLog\n(rastreamento por tenant)"]
        L3["3. project_id em Events\n(dados nunca cruzam tenants)"]
        L4["4. JWT user.customer_id\n(admin só vê seu tenant)"]
    end

    PA --> IA --> MA --> EA
    PB --> IB --> MB --> EB
    UA --> PA
    UB --> PB
```

---

## 11. Decisões de Arquitetura (ADRs)

### ADR-001: Solid Queue em vez de Sidekiq

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Necessidade de background jobs para processamento assíncrono |
| **Decisão** | Usar Solid Queue (PostgreSQL-backed) em vez de Sidekiq (Redis) |
| **Consequências** | ✅ Sem Redis adicional · ✅ Transações ACID com o banco principal · ✅ Menor complexidade operacional · ⚠️ Menor throughput em cenários de altíssimo volume |

---

### ADR-002: UUIDs como Primary Keys

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Sistema multi-tenant com possível distribuição futura |
| **Decisão** | UUIDs gerados via `pgcrypto` (`gen_random_uuid()`) |
| **Consequências** | ✅ IDs não sequenciais (segurança) · ✅ Safe para merge de dados entre ambientes · ⚠️ Índices B-tree ligeiramente menos eficientes que inteiros |

---

### ADR-003: JSONB para Payload e Credentials

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Payloads de eventos são heterogêneos; credentials variam por sistema |
| **Decisão** | JSONB para `events.payload`, `integrations.encrypted_credentials` e `mappings.rules` |
| **Consequências** | ✅ Schema flexível por tipo de integração · ✅ Indexação GIN para buscas · ✅ `dig` nativo do Ruby para extração · ⚠️ Sem validação de schema no banco |

---

### ADR-004: Template Method para Conectores

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Múltiplos sistemas destino com protocolo de entrega diferente mas ciclo de vida idêntico |
| **Decisão** | `BaseConnector` define `deliver!`; subclasses implementam `execute_delivery` |
| **Consequências** | ✅ Logging e error handling centralizados · ✅ Fácil adição de novos conectores · ✅ Testabilidade isolada por conector |

---

### ADR-005: JWT Stateless com Denylist no PostgreSQL

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | API stateless sem sessão; necessidade de logout real |
| **Decisão** | `devise-jwt` com `JwtDenylist` strategy no PostgreSQL |
| **Consequências** | ✅ Logout real sem Redis · ✅ Consistência transacional · ⚠️ Cresce com o tempo (necessita limpeza periódica de tokens expirados) |

---

### ADR-006: No-Code Mapping Engine

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Clientes precisam mapear campos sem escrever código Ruby |
| **Decisão** | JSONB `rules` em `Mapping` + `MappingEngine` + `DataTransformer` |
| **Consequências** | ✅ Novos mapeamentos sem deploy · ✅ Transformações extensíveis · ⚠️ Erros nas rules são detectados apenas em runtime |

---

### ADR-007: ActiveRecord::Encryption para Credenciais de Integração

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | `integrations.encrypted_credentials` armazenava dados sensíveis (tokens, senhas, client_secrets) como JSONB texto puro, legível por qualquer DBA |
| **Decisão** | Usar `ActiveRecord::Encryption` nativo do Rails 8 com `encrypts :credentials_ciphertext` (AES-256-GCM). Coluna renomeada para `credentials_ciphertext` (tipo `text`). Accessor `credentials` transparente com alias `encrypted_credentials` para retrocompatibilidade. Chaves via `ENV` com fallback para `credentials.yml.enc`. |
| **Consequências** | ✅ Criptografia em repouso sem dependência externa · ✅ Zero mudanças na API do modelo (alias garante retrocompat) · ✅ Suporte nativo a CI via variáveis de ambiente · ⚠️ Índice GIN removido (coluna criptografada não é indexada no banco) · ⚠️ Requer gestão segura de 3 chaves em produção |

---

### ADR-008: Renomeio File → EventFile

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | A classe `File < ApplicationRecord` sobrescrevia silenciosamente `::File` nativo do Ruby, causando potenciais falhas em `File.read`, `File.open` e bibliotecas internas |
| **Decisão** | Renomear modelo para `EventFile`, tabela para `event_files`. Alias `event_files` no `Event`. Migration `rename_table` para zero downtime em ambiente de produção. |
| **Consequências** | ✅ Elimina colisão com Ruby core · ✅ Nome mais semântico · ⚠️ Breaking change em qualquer código que referenciava `File.find` ou `has_many :files` diretamente |

---

### ADR-009: Remoção de Verificações Dinâmicas de Schema (column_names)

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | `EventLifecycleManager` realizava consultas dinâmicas de metadados (`AuditLog.column_names`) em tempo de execução dentro de blocos transacionais críticos, causando gargalos de performance e riscos de comportamento não determinístico. |
| **Decisão** | Adotar atribuições de atributos estáticos e alinhados diretamente ao schema real e fixo da tabela `audit_logs` (como `action` e `details`), removendo qualquer dependência de introspecção do ActiveRecord. |
| **Consequências** | ✅ Ganho significativo de performance ao evitar consultas repetitivas de metadados de banco de dados · ✅ Comportamento determinístico e contratos de dados explícitos · ⚠️ Requer refatoração explícita do código de auditoria caso o schema venha a mudar no futuro |

---

### ADR-010: Controle de Acesso por Roles, CORS Dinâmico e Rack::Attack

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Necessidade de conectar de forma robusta e segura o painel administrativo React com o Rails 8 API, corrigindo permissões frágeis (`customer_id == 1`), vazamento de token no body e adicionando controle contra abuso e força bruta. |
| **Decisão** | 1. Implementar o enum `role` no modelo `User` para controle de acesso declarativo no frontend.<br>2. Transmitir o token JWT apenas no header `Authorization` no login/logout.<br>3. Carregar origens do CORS dinamicamente da ENV `CORS_ORIGINS`.<br>4. Implementar a gem `rack-attack` com limites de requisição por IP para proteção dos endpoints de login e ingestão. |
| **Consequências** | ✅ Sessão e tokens protegidos contra interceptações simples · ✅ Facilidade de implantação multi-ambiente via ENV · ✅ Proteção robusta contra brute force e ataques de negação de serviço (DoS) · ⚠️ Dependência de cache/Redis ativa para contagem dos limites |

---

### ADR-011: Transição de Estado Atômica no Processamento de Eventos

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | Em cenários de alta concorrência com múltiplos workers de background (Solid Queue) e retentativas automáticas, havia o risco de race condition onde dois workers tentavam processar o mesmo evento `PENDING` simultaneamente, gerando chamadas duplicadas nos conectores externos. |
| **Decisão** | Adotar uma instrução de alteração de status atômica no início da execução do job usando `Event.where(id: event_id, status: "PENDING").update_all(status: "PROCESSING")`. Se o retorno for `1`, o worker adquiriu a trava exclusiva e prossegue; se for `0`, o worker aborta imediatamente a execução. |
| **Consequências** | ✅ Prevenção total de processamento duplicado sem necessidade de travas distribuídas (Redis locks) · ✅ Aproveitamento de transações ACID nativas do PostgreSQL · ⚠️ Em caso de falha catastrófica do worker durante o processamento, o evento permanece como `PROCESSING` e precisará de intervenção ou limpeza do supervisor. |

---

### ADR-012: Padronização da Esteira de Conectores (WebhookAdapterConnector)

| | Detalhe |
|---|---|
| **Status** | Aceito |
| **Contexto** | O envio de webhooks era tratado de forma ad-hoc pela classe `WebhookDispatcher`, que não herdava de `BaseConnector`, duplicando a lógica de logs, auditoria, tratamento de retry e salvamento de `Job`. |
| **Decisão** | Remover a classe obsoleta `WebhookDispatcher` e substituí-la por `WebhookAdapterConnector`, herdando diretamente de `BaseConnector` e integrando-se nativamente ao motor de mapeamento dinâmico. |
| **Consequências** | ✅ Eliminação de código redundante (DRY) · ✅ Auditoria e monitoramento unificados para todas as esteiras (Salesforce, SAP, Webhook) · ✅ Centralização das regras de tratamento de exceções HTTP e timeouts na camada base. |


