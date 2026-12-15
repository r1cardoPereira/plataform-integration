# app/jobs/process_event_job.rb
require "net/http"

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
    failed_integrations = []

    mappings_processed.each do |item|
      mapping     = Mapping.find_by(id: item[:mapping_id])
      integration = mapping&.integration

      unless integration
        dispatch_errors << "mapping_id=#{item[:mapping_id]} (integration não encontrada)"
        next
      end

      job_log = event.jobs.create!(status: "running")

      success = dispatch_to_connector(integration, item[:payload], job_log)
      unless success
        dispatch_errors << "mapping_id=#{item[:mapping_id]}"
        failed_integrations << integration
      end
    end

    # 3. Finaliza o ciclo, agenda retry exponencial ou envia para DLQ
    if dispatch_errors.empty?
      EventLifecycleManager.finalize!(
        event, "SUCCESS",
        message: "Pipeline concluído. #{mappings_processed.size} mapeamento(s) entregue(s) com sucesso."
      )
    else
      handle_dispatch_failure(event, dispatch_errors, failed_integrations.uniq)
    end

  rescue StandardError => e
    EventLifecycleManager.finalize!(
      event, "FAILED",
      message: "Erro crítico no pipeline: #{e.message}"
    ) if event
    raise e
  end

  private

  # Roteia para o conector correto via ConnectorRegistry baseado no system_type da Integration.
  def dispatch_to_connector(integration, payload, job_log)
    ConnectorRegistry.build(integration, payload, job_log).deliver!
  end

  # Decide entre falha imediata (max_retries=0), novo agendamento com backoff exponencial ou DLQ.
  #
  # @param event [Event] evento processado
  # @param dispatch_errors [Array<String>] lista de falhas de despacho
  # @param failed_integrations [Array<Integration>] integrações que falharam
  def handle_dispatch_failure(event, dispatch_errors, failed_integrations)
    configured = failed_integrations.select { |i| i.max_retries.to_i > 0 }
    if configured.empty?
      EventLifecycleManager.finalize!(
        event, "FAILED",
        message: "Falha no despacho de #{dispatch_errors.size} mapeamento(s): #{dispatch_errors.join(', ')}"
      )
      return
    end

    max_retries = configured.map(&:max_retries).min
    base_backoff = configured.map(&:retry_backoff_seconds).max

    if event.retry_count < max_retries
      schedule_retry(event, dispatch_errors, max_retries, base_backoff)
    else
      EventLifecycleManager.finalize!(
        event, "DEAD_LETTER",
        message: "Evento movido para DLQ após #{event.retry_count} tentativa(s): #{dispatch_errors.join(', ')}"
      )
      notify_dlq_webhooks(event, dispatch_errors, failed_integrations)
    end
  end

  def schedule_retry(event, dispatch_errors, max_retries, base_backoff)
    next_attempt = event.retry_count + 1
    delay_seconds = base_backoff * (2**(next_attempt - 1))

    ActiveRecord::Base.transaction do
      event.update!(status: "PENDING", retry_count: next_attempt)
      AuditLog.create!(
        event_id: event.id,
        customer_id: event.project&.customer_id,
        action: "event_retry_scheduled",
        details: "Tentativa #{next_attempt}/#{max_retries} agendada em #{delay_seconds}s após falha: #{dispatch_errors.join(', ')}"
      )
    end

    ProcessEventJob.set(wait: delay_seconds.seconds).perform_later(event.id)
  end

  def notify_dlq_webhooks(event, dispatch_errors, failed_integrations)
    urls = failed_integrations.filter_map { |i| i.dlq_webhook_url.presence }.uniq
    urls.each do |raw_url|
      uri = OutboundUrlGuard.validate!(raw_url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = 5
      http.read_timeout = 5

      request = Net::HTTP::Post.new(uri.request_uri.presence || "/")
      request["Content-Type"] = "application/json"
      request.body = {
        event_id: event.id,
        external_id: event.external_id,
        event_type: event.event_type,
        status: "DEAD_LETTER",
        retry_count: event.retry_count,
        errors: dispatch_errors
      }.to_json
      http.request(request)
    rescue StandardError => e
      Rails.logger.warn("[ProcessEventJob] Falha ao notificar DLQ webhook (#{raw_url}): #{e.message}")
    end
  end
end
