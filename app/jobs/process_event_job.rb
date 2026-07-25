# app/jobs/process_event_job.rb
class ProcessEventJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    # Transição atômica de status para evitar processamento paralelo
    updated_rows = Event.where(id: event_id, status: "PENDING").update_all(status: "PROCESSING")
    return if updated_rows == 0

    event = Event.find_by(id: event_id)
    return unless event

    # 1. Executa o MappingEngine para transformar o payload conforme as regras JSONB
    mappings_processed = MappingEngine.new(event).execute!

    if mappings_processed.empty?
      EventLifecycleManager.finalize!(
        event, "SUCCESS",
        message: "Nenhum mapeamento ativo encontrado para o event_type '#{event.event_type}'. Evento ignorado."
      )
      return
    end

    # 2. Despacha cada payload para o conector correto baseado no system_type da Integration
    dispatch_errors = []

    mappings_processed.each do |item|
      mapping     = Mapping.find_by(id: item[:mapping_id])
      integration = mapping&.integration

      unless integration
        dispatch_errors << "mapping_id=#{item[:mapping_id]} (integration não encontrada)"
        next
      end

      job_log = event.jobs.create!(status: "running")

      success = dispatch_to_connector(integration, item[:payload], job_log)
      dispatch_errors << "mapping_id=#{item[:mapping_id]}" unless success
    end

    # 3. Finaliza o ciclo com auditoria transacional
    if dispatch_errors.empty?
      EventLifecycleManager.finalize!(
        event, "SUCCESS",
        message: "Pipeline concluído. #{mappings_processed.size} mapeamento(s) entregue(s) com sucesso."
      )
    else
      EventLifecycleManager.finalize!(
        event, "FAILED",
        message: "Falha no despacho de #{dispatch_errors.size} mapeamento(s): #{dispatch_errors.join(', ')}"
      )
    end

  rescue StandardError => e
    EventLifecycleManager.finalize!(
      event, "FAILED",
      message: "Erro crítico no pipeline: #{e.message}"
    ) if event
    raise e
  end

  private

  # Roteia para o conector correto baseado no system_type da Integration
  def dispatch_to_connector(integration, payload, job_log)
    connector = case integration.system_type
    when "salesforce"
                  SalesforceConnector.new(integration, payload, job_log)
    when "sap"
                  SapConnector.new(integration, payload, job_log)
    when "webhook"
                  build_webhook_dispatcher(integration, payload, job_log)
    else
                  raise StandardError, "system_type desconhecido: '#{integration.system_type}'"
    end

    connector.deliver!
  end

  # WebhookDispatcher tem interface diferente dos conectores — adapta para o padrão deliver!
  def build_webhook_dispatcher(integration, payload, job_log)
    WebhookAdapterConnector.new(integration, payload, job_log)
  end
end
