# Arquitetura do Sistema - Plataform Integration

Este documento detalha a arquitetura técnica, segurança, topologia de rede e esteiras de CI/CD da aplicação **Plataform Integration**.

---

## 📄 Diagrama de Arquitetura Técnica

```mermaid
graph TD
    User[📱 Usuário / Navegador] -->|HTTPS| Vercel[⚡ Vercel Frontend: app.ricardopereira.api.br]
    Vercel -->|API Calls HTTPS| CF[🛡️ Cloudflare Proxy 🟠: api.ricardopereira.api.br]
    CF -->|IP AWS Oculto| Nginx[🌐 Nginx Proxy / Rate Limit]
    Nginx -->|Proxy Pass local:8000| Puma[💎 Rails 8 API - Container Web]
    Puma -->|SQL Queries| DB[(🐘 Supabase Postgres)]
    Puma -->|Cache / Rate Limit| Redis[🔴 Redis 7 Container]
```

---

## 🔐 Fluxo de Autenticação OAuth (Google & GitHub)

```mermaid
sequenceDiagram
    autonumber
    actor User as Usuário (Browser)
    participant Front as Vercel (app.ricardopereira.api.br)
    participant CF as Cloudflare (api.ricardopereira.api.br)
    participant Rails as Rails 8 API (AWS Lightsail)
    participant Auth as Google / GitHub OAuth

    User->>Front: Clica em "Login com Google/GitHub"
    Front->>CF: Redireciona para /api/v1/auth/:provider
    CF->>Rails: Repassa a requisição de login
    Rails->>Auth: Redireciona para a tela de permissão da Google/GitHub
    Auth-->>User: Exibe tela de consentimento
    User->>Auth: Autoriza o acesso
    Auth->>CF: Callback para https://api.ricardopereira.api.br/api/v1/auth/:provider/callback
    CF->>Rails: Processa token de callback
    Rails->>Rails: Valida ou cria usuário no Supabase Postgres
    Rails-->>Front: Retorna JWT e redireciona usuário autenticado
```

---

## 🚀 Esteira de CI/CD Sequencial

```mermaid
graph TD
    Push[git push main] --> CI[⚙️ GitHub Actions: CI Pipeline]
    
    subgraph CI_Stage [Integração Contínua]
        CI -->|1. Linter| Rubocop[RuboCop / Pre-commit]
        CI -->|2. Testes| RSpec[RSpec Test Suite]
        CI -->|3. Audit| Audit[Bundler Audit]
    end

    RSpec -->|Passou em tudo| CD[🚀 GitHub Actions: CD Pipeline]
    
    subgraph CD_Stage [Implantação Contínua]
        CD -->|1. Build & Tag| GHCR[📦 GitHub Container Registry]
        CD -->|2. OIDC Sem Senha| IAM[🔑 AWS IAM OIDC Role]
        IAM -->|3. Injeção em Memória| SM[🔒 AWS Secrets Manager]
        SM -->|4. Deploy SSH| VM[💻 AWS Lightsail VM]
        VM -->|5. Zero Disk Secrets| Live[🟢 Produção Atualizada sem .env]
    end
```

---

## 🛠️ Especificação da Infraestrutura

- **Backend API:** Rails 8 API (Puma) em contêiner Docker.
- **Worker:** Solid Queue worker dedicado para tarefas assíncronas.
- **Cache & Rate Limit:** Redis 7 (Alpine) com persistência AOF.
- **Proxy Reverso:** Nginx com limites de tamanho de requisição e rotamento para Puma.
- **Segurança de Variáveis:** AWS Secrets Manager (`plataform-integration/production`) injetado via memória no deploy (sem arquivo `.env` em disco).
- **Autenticação de Deploy:** AWS OIDC Federation via GitHub Actions Role (`GitHubActions-Lightsail-Role`).
