# config/initializers/observability.rb
# Assinatura de eventos internos Rails/ActiveJob para alimentar métricas Prometheus
# sem adicionar dependências externas ao runtime da API.
Rails.application.config.after_initialize do
  next if defined?(Rails::Console)

  ActiveSupport::Notifications.subscribe("process_action.action_controller") do |_name, start, finish, _id, payload|
    next if payload[:controller] == "MetricsController"

    status = payload[:status] || (payload[:exception_object].present? ? 500 : 200)
    Observability::MetricsStore.record_http(
      method: payload[:method],
      status: status,
      controller: payload[:controller],
      action: payload[:action],
      duration_seconds: (finish - start).to_f
    )
  end

  ActiveSupport::Notifications.subscribe("perform.active_job") do |_name, start, finish, _id, payload|
    job = payload[:job]
    status = payload[:exception_object].present? ? "failed" : "success"

    Observability::MetricsStore.record_job(
      job_class: job.class.name,
      status: status,
      duration_seconds: (finish - start).to_f
    )
  end
end
