# app/jobs/pending_event_processor_job.rb
class PendingEventProcessorJob < ApplicationJob
  queue_as :default

  def perform
    # Busca apenas eventos com status PENDING e distribui em lotes seguros (find_each)
    # para evitar sobrecarga de memória na máquina
    Event.where(status: "PENDING").find_each do |event|
      ProcessEventJob.perform_later(event.id)
    end
  end
end
