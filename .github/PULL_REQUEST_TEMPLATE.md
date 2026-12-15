## Resumo
Descreva o que foi alterado e o motivo.

## Tipo de mudança
- [ ] Novo conector (`app/services/connectors/*_connector.rb`)
- [ ] Correção de bug
- [ ] Melhoria de arquitetura / performance
- [ ] Documentação

## Checklist
- [ ] Testes RSpec passando (`bundle exec rspec`)
- [ ] RuboCop sem ofensas (`bin/rubocop`)
- [ ] Brakeman sem alertas (`bin/brakeman --no-pager`)
- [ ] Swagger atualizado se houve alteração de contrato HTTP (`rake rswag:specs:swaggerize`)
- [ ] Nenhum segredo ou `.env` incluído no diff
