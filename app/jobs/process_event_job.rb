# app/jobs/process_event_job.rb
class ProcessEventJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    event = Event.find_by(id: event_id)
    return unless event

    # 1. Executa as transformações de regras sem código (Fase PIPE-002)
    # mappings_processed trará um array com [{ mapping_id: X, payload: { ... } }]
    mappings_processed = MappingEngine.new(event).execute!

    # 2. Despacha cada payload transformado para o seu respectivo conector HTTP (Fase PIPE-003)
    mappings_processed.each do |item|
      WebhookDispatcher.new(item[:mapping_id], item[:payload], event).dispatch!
    end
  end
end
