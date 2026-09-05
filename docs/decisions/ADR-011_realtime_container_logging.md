# ADR-011: Configuração de Sincronização de Logs em Tempo Real para Containers (Stdout Sync)

## Status: Aceito
## Data: 2026-07-15

## Contexto
Durante a execução da aplicação e do worker (Solid Queue) em containers Docker, observou-se que os logs emitidos pelo Ruby/Rails ficavam represados (buffered) e não apareciam no console do container em tempo real. Isso dificultava o monitoramento de saúde do worker, dando a falsa impressão de que os processos estavam inativos ou travados na inicialização.

## Decisão
Decidimos desativar o buffering do log padrão do Ruby no boot da aplicação e implementar um sinalizador visual simples no log assim que a inicialização for concluída.

As seguintes modificações foram realizadas:
1. Adição de `$stdout.sync = true` no arquivo `config/boot.rb` para garantir que toda saída gravada em `STDOUT` seja enviada imediatamente, sem buffering.
2. Criação do inicializador `config/initializers/boot_logger.rb` que imprime uma mensagem explícita no log (`[BOOT] Plataforma de Integração inicializada com sucesso!...`) assim que o Rails conclui o carregamento do framework e dos recursos.
3. Configuração de `config.log_level = :info` e uso do `ActiveSupport::Logger.new(STDOUT)` simples no arquivo `config/environments/development.rb` quando executado via container Docker (com a env `RAILS_LOG_TO_STDOUT` presente). Isso elimina o erro `NoMethodError` do `SimpleFormatter` e silencia as queries repetitivas de SQL do Solid Queue em desenvolvimento, deixando os logs limpos.

## Consequências
✅ **Log em tempo real:** Qualquer mensagem de log do Rails ou do Solid Queue será exibida imediatamente no console do Docker (`docker logs`), permitindo auditoria instantânea do processamento de jobs.
✅ **Confirmação visual no Boot:** O container agora indica claramente no console que a aplicação iniciou com sucesso e está operando de forma saudável.
✅ **Redução drástica de ruído:** As consultas de banco (SQL) do Solid Queue em nível `:debug` foram silenciadas, mantendo o console focado apenas em inicialização, logs do servidor, início/fim de processamento de jobs e erros reais.
❌ **Desvantagem:** Um aumento muito sutil de I/O em cenários de log extremamente volumosos devido à falta de buffer, embora este seja o padrão exigido na arquitetura de microserviços e containers modernos.
⚠️ **Limitação:** Se o desenvolvedor precisar auditar queries SQL no console do container, ele precisará alterar temporariamente o nível de log de desenvolvimento de `:info` para `:debug`.

