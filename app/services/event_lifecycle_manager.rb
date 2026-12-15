# app/services/event_lifecycle_manager.rb
class EventLifecycleManager
  VALID_STATUSES = %w[SUCCESS FAILED DEAD_LETTER].freeze

  def self.finalize!(event, status, message: nil, metadata: {})
    clean_status = status.to_s.upcase.strip

    unless VALID_STATUSES.include?(clean_status)
      raise ArgumentError, "Status de finalização inválido: '#{status}'. Use SUCCESS, FAILED ou DEAD_LETTER."
    end

    # 🛡️ Garantia de Atomicidade: Rollback se a auditoria quebrar
    ActiveRecord::Base.transaction do
      # 1. Atualiza o status do evento principal
      event_attrs = { status: clean_status }
      event_attrs[:dead_lettered_at] = Time.current if clean_status == "DEAD_LETTER"
      event.update!(event_attrs)

      # 2. Resgata a mensagem destinada ao campo obrigatório 'details'
      log_message = message || "Evento processado com o estado final: #{clean_status}."

      # 3. Monta os atributos em conformidade estrita com as validações do modelo
      attributes = {
        event_id: event.id,
        customer_id: event.project&.customer_id,
        action: clean_status == "DEAD_LETTER" ? "event_dead_lettered" : "event_processed",
        details: log_message
      }

      # 4. Salva o Log de Auditoria blindado
      AuditLog.create!(attributes)
    end

    true
  rescue StandardError => e
    Rails.logger.error("[EventLifecycleManager] Falha crítica ao fechar ciclo do evento #{event&.id}: #{e.message}")
    raise e
  end
end
