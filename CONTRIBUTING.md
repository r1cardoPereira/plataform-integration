# Contribuindo com o Platform Integration

Obrigado pelo interesse em contribuir! Este repositório usa um **Connector SDK declarativo** para facilitar a adição de novos destinos de integração com o mínimo de código repetitivo.

---

## Setup Local em 1 Comando

Pré-requisitos: Docker e Docker Compose.

```bash
docker compose -f docker-compose.dev.yml up -d --build
docker compose -f docker-compose.dev.yml exec web bin/rails db:prepare db:seed
```

A API estará disponível em `http://localhost:3000` (Swagger UI em `http://localhost:3000/api-docs`).

Conta demo criada pelo seed:
- Email: `dev@hub.dev`
- Senha: `password123`

---

## Criando um Novo Conector em 5 Minutos

1. Gere o scaffold do conector e do seu spec RSpec:

```bash
docker compose -f docker-compose.dev.yml exec web bin/rails generate connector discord
```

Isso cria:
- `app/services/connectors/discord_connector.rb`
- `spec/services/connectors/discord_connector_spec.rb`

2. Declare metadados e campos de credenciais em `Connectors::DiscordConnector`:

```ruby
module Connectors
  class DiscordConnector < BaseConnector
    connector_key "discord"
    connector_label "Discord Webhook"
    connector_category "messaging"
    connector_description "Envia alertas formatados para canais Discord."

    credential_field :webhook_url, label: "Webhook URL", type: "url", required: true, secret: true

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
   - `Integration` passa a aceitar `"discord"` sem editar o model.
   - `ProcessEventJob` roteia para `Connectors::DiscordConnector` automaticamente.
   - `GET /api/v1/connectors` expõe o schema para o frontend renderizar o formulário dinamicamente.
   - Campos com `secret: true` são mascarados automaticamente nas respostas da API.

---

## Checklist Antes de Abrir PR

```bash
# 1. Suíte de testes RSpec
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rspec

# 2. Linter Rails Omakase
docker compose -f docker-compose.dev.yml exec -T web bin/rubocop

# 3. Análise estática de segurança
docker compose -f docker-compose.dev.yml exec -T web bin/brakeman --no-pager

# 4. Atualizar OpenAPI se alterou endpoints/schemas
docker compose -f docker-compose.dev.yml exec -T -e RAILS_ENV=test web bundle exec rake rswag:specs:swaggerize
```

- Mantenha PRs focados (idealmente abaixo de 400 linhas alteradas).
- Toda regra de negócio ou novo conector deve vir acompanhado de testes unitários com WebMock (sem chamadas externas reais na suíte).
