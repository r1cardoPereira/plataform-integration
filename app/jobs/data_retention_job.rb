# app/jobs/data_retention_job.rb
class DataRetentionJob < ApplicationJob
  queue_as :default

  DEFAULT_RETENTION_DAYS = 30
  BATCH_SIZE = 500
  TERMINAL_STATUSES = %w[SUCCESS FAILED].freeze

  # Remove em lotes eventos finalizados (SUCCESS/FAILED) e seus registros
  # associados (audit_logs, jobs e event_files) mais antigos que `days`.
  #
  # @param days [Integer] janela de retenção em dias (<= 0 desabilita a limpeza)
  # @return [Integer] total de eventos removidos
  def perform(days = ENV.fetch("DATA_RETENTION_DAYS", DEFAULT_RETENTION_DAYS).to_i)
    return 0 if days <= 0

    cutoff = days.days.ago
    removed = 0

    Event.where(status: TERMINAL_STATUSES)
         .where("created_at < ?", cutoff)
         .in_batches(of: BATCH_SIZE) do |batch|
      event_ids = batch.pluck(:id)
      next if event_ids.empty?

      AuditLog.where(event_id: event_ids).delete_all
      Job.where(event_id: event_ids).delete_all
      EventFile.where(event_id: event_ids).delete_all
      removed += Event.where(id: event_ids).delete_all
    end

    Rails.logger.info("[DataRetentionJob] Removidos #{removed} evento(s) anteriores a #{cutoff.iso8601}")
    removed
  end
end
