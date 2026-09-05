# config/initializers/boot_logger.rb
# Esse initializer garante que uma mensagem clara seja impressa no log assim que o boot da aplicação Rails e do Worker for concluído.
# Como o $stdout.sync está ativo em config/boot.rb, a mensagem aparecerá instantaneamente nos logs do container.

Rails.application.config.after_initialize do
  Rails.logger.info "[BOOT] Plataforma de Integração inicializada com sucesso! Processo PID: #{Process.pid} está ativo e em funcionamento."
end
