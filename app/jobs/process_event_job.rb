# app/jobs/process_event_job.rb
class ProcessEventJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    event = Event.find_by(id: event_id)
    return unless event

    # 1. Executa as transformações de regras sem código (Fase PIPE-002)
    mappings_processed = MappingEngine.new(event).execute!

    # 2. Despacha cada payload transformado para o seu respectivo conector HTTP (Fase PIPE-003)
    dispatch_errors = []
    mappings_processed.each do |item|
      success = WebhookDispatcher.new(item[:mapping_id], item[:payload], event).dispatch!
      dispatch_errors << item[:mapping_id] unless success
    end

    # 3. Finaliza o ciclo com auditoria transacional (Issue #8)
    if dispatch_errors.empty?
      EventLifecycleManager.finalize!(
        event,
        "SUCCESS",
        message: "Pipeline concluído. #{mappings_processed.size} mapeamento(s) processado(s) com sucesso."
      )
    else
      EventLifecycleManager.finalize!(
        event,
        "FAILED",
        message: "Falha no despacho de #{dispatch_errors.size} mapeamento(s): #{dispatch_errors.join(', ')}"
      )
    end
  rescue StandardError => e
    # Garante auditoria mesmo em falhas catastróficas (ex: MappingEngine explodindo)
    EventLifecycleManager.finalize!(
      event,
      "FAILED",
      message: "Erro crítico no pipeline: #{e.message}"
    ) if event
    raise e
  end
end
