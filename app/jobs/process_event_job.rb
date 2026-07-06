# app/jobs/process_event_job.rb
class ProcessEventJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    event = Event.find_by(id: event_id)
    return unless event

    # Executa o motor de transformação lendo as regras dinâmicas
    MappingEngine.new(event).execute!
  end
end
