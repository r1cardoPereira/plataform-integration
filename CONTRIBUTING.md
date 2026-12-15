# Contribuindo com o Platform Integration

Obrigado pelo interesse em contribuir! Este repositório usa um **Connector SDK declarativo** (`BaseConnector` + `ConnectorRegistry`) para adicionar novos destinos de integração com mínimo acoplamento e zero hardcode no frontend.

---

## Setup Local em 1 Comando

Pré-requisitos: **Docker** e **Docker Compose**.

```bash
docker compose -f docker-compose.dev.yml up -d --build
docker compose -f docker-compose.dev.yml exec web bin/rails db:prepare db:seed
```

- API local: `http://localhost:3000`
- Swagger UI: `http://localhost:3000/api-docs`
- Conta demo (`development`): `dev@hub.dev` / `password123`

---

## Criando um Novo Conector em 5 Minutos

1. Gere o scaffold do conector e do spec RSpec:

```bash
docker compose -f docker-compose.dev.yml exec web bin/rails generate connector discord
```

Arquivos criados:
- `app/services/connectors/discord_connector.rb`
- `spec/services/connectors/discord_connector_spec.rb`

2. Declare metadados, campos secretos (`secret: true`) e regras condicionais (`visible_when`) em `Connectors::DiscordConnector`:

```ruby
module Connectors
  class DiscordConnector < BaseConnector
    connector_key "discord"
    connector_label "Discord Webhook"
    connector_category "messaging"
    connector_description "Envia alertas formatados para canais Discord."

    credential_field :webhook_url, label: "Webhook URL", type: "url", required: true, secret: true
    credential_field :mode, label: "Modo de Envio", type: "select", default: "embed",
                     options: [ { value: "embed", label: "Embed Estruturado" }, { value: "text", label: "Texto Simples" } ]
    credential_field :username, label: "Nome do Bot", type: "text",
                     visible_when: { field: "mode", equals: "embed" }

    protected

    def execute_delivery
      # Envio HTTP usando `credentials["webhook_url"]` e `extracted_data_payload`
    end

    def perform_connection_test
      # Handshake leve usado por POST /api/v1/integrations/:id/test
    end
  end
end
```

3. O `ConnectorRegistry` descobre automaticamente `app/services/connectors/*_connector.rb`:
   - `Integration` aceita a nova chave sem editar o model.
   - `ProcessEventJob` roteia o despacho automaticamente.
   - `GET /api/v1/connectors` expõe o schema (incluindo `visible_when`) para o frontend gerar o formulário.
   - Campos com `secret: true` são mascarados (`"••••••••"`) na API e preservados em `PATCH`.

---

## Auditoria & Checklist Obrigatório Antes do PR

Execute a auditoria rápida pré-PR e a suíte RSpec antes de enviar sua branch:

```bash
# 1. Auditoria de segurança + lint (Brakeman + bundler-audit check --update + RuboCop)
./bin/audit

# 2. Smoke test clean-room self-hosted (valida docker-compose.yml com Postgres 16 vazio, sem internet/serviços externos)
./bin/smoke_self_hosted

# 3. Suíte de testes RSpec
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rspec

# 3. Atualizar OpenAPI/Swagger caso tenha alterado rotas ou schemas
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rake rswag:specs:swaggerize
```

*(Dica)* Instale o hook local para rodar `./bin/audit` automaticamente antes de todo `git push`:

```bash
cat <<'EOF' > .git/hooks/pre-push
#!/usr/bin/env bash
set -euo pipefail
exec "$(git rev-parse --show-toplevel)/bin/audit"
EOF
chmod +x .git/hooks/pre-push
```

### Padrões de PR
- Mantenha PRs focados (idealmente até 400 linhas alteradas e 10 arquivos).
- Toda regra de negócio ou novo conector deve incluir testes unitários com WebMock (sem chamadas externas reais).
- Nunca commite arquivos `.env`, chaves privadas ou segredos reais.
