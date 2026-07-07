# app/services/base_connector.rb
class BaseConnector
  attr_reader :integration, :payload, :job_log

  def initialize(integration, payload, job_log)
    @integration = integration
    @payload = payload
    @job_log = job_log
  end

  # Método mestre protegido por tratamento de exceções global
  def deliver!
    # 1. Atualiza o estado do log de auditoria para execução activa
    job_log.update!(status: "running") if job_log.present?

    # 2. Invoca o método customizado da subclasse destino
    response_message = execute_delivery

    # 3. Se chegou aqui sem estourar erros, carimba o sucesso
    handle_success(response_message || "Dados transmitidos com sucesso.")
  rescue NotImplementedError => e
    handle_failure("Erro de Infraestrutura: #{e.message}")
    raise e # Relança pois este é um erro de desenvolvimento (código incompleto)
  rescue StandardError => e
    # Captura timeouts, quedas de conexão HTTP, DNS inválido, etc.
    handle_failure("Falha de Rede/Conector: #{e.message}")
  end

  protected

  # Assinatura obrigatória. Se a subclasse não criar este método, o Rails barra a execução
  def execute_delivery
    raise NotImplementedError, "A classe #{self.class.name} deve implementar o método protegido '#{__method__}'"
  end

  # Helpers utilitários compartilhados por todos os conectores futuros
  def credentials
    @integration.encrypted_credentials || {}
  end

  private

  def handle_success(message)
    job_log.update!(status: "success", error_message: message.truncate(250)) if job_log.present?
    true
  end

  def handle_failure(error_message)
    job_log.update!(status: "failed", error_message: error_message.truncate(250)) if job_log.present?
    false
  end
end
