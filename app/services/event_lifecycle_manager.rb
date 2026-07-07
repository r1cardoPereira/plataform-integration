# app/services/event_lifecycle_manager.rb
class EventLifecycleManager
  VALID_STATUSES = %w[SUCCESS FAILED].freeze

  def self.finalize!(event, status, message: nil, metadata: {})
    clean_status = status.to_s.upcase.strip

    unless VALID_STATUSES.include?(clean_status)
      raise ArgumentError, "Status de finalização inválido: '#{status}'. Use SUCCESS ou FAILED."
    end

    # 🛡️ Garantia de Atomicidade: Rollback se a auditoria quebrar
    ActiveRecord::Base.transaction do
      # 1. Atualiza o status do evento principal
      event.update!(status: clean_status)

      # 2. Resgata a mensagem destinada ao campo obrigatório 'details'
      log_message = message || "Evento processado com o estado final: #{clean_status}."

      # 3. Monta os atributos em conformidade estrita com as validações do teu modelo
      attributes = {
        event_id: event.id,
        customer_id: event.project&.customer_id,
        details: log_message
      }

      # 4. Adiciona campos opcionais apenas se existirem fisicamente na tabela
      columns = AuditLog.column_names
      attributes[:status] = clean_status.downcase if columns.include?("status")
      attributes[:action] = "event_processed" if columns.include?("action")

      if columns.include?("metadata")
        attributes[:metadata] = metadata.merge(
          processed_at: Time.current,
          environment: Rails.env,
          engine_version: "v2.0"
        )
      end

      # 5. Salva o Log de Auditoria blindado
      AuditLog.create!(attributes)
    end

    true
  rescue StandardError => e
    Rails.logger.error("[EventLifecycleManager] Falha crítica ao fechar ciclo do evento #{event&.id}: #{e.message}")
    raise e
  end
end
