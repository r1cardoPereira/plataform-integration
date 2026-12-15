# app/services/observability/prometheus_exporter.rb
module Observability
  # Serializa métricas de domínio e runtime no formato texto Prometheus 0.0.4.
  class PrometheusExporter
    KNOWN_EVENT_STATUSES = %w[PENDING PROCESSING SUCCESS FAILED DEAD_LETTER].freeze

    class << self
      # Renderiza o payload completo para scrape no endpoint `/metrics`.
      #
      # @return [String] texto no formato Prometheus exposition 0.0.4
      def render
        lines = []
        snapshot = MetricsStore.snapshot

        append_gauge(lines, "platform_up", "Status de disponibilidade da API (1 = saudável)", [ [ {}, 1 ] ])
        append_gauge(lines, "platform_events_total", "Total de eventos persistidos agrupados por status", event_samples)
        append_gauge(lines, "platform_integrations_total", "Total de integrações por conector e estado ativo", integration_samples)
        append_gauge(lines, "platform_jobs_total", "Total de logs de despacho por status", job_samples)
        append_gauge(lines, "platform_agent_tokens_active", "Tokens de agentes IA (MCP) ativos no momento", [ [ {}, active_agent_tokens_count ] ])

        append_http_metrics(lines, snapshot)
        append_active_job_metrics(lines, snapshot)

        "#{lines.join("\n")}\n"
      end

      private

      def event_samples
        counts = Event.group(:status).count
        statuses = (KNOWN_EVENT_STATUSES + counts.keys).uniq
        statuses.map { |st| [ { status: st }, counts.fetch(st, 0) ] }
      end

      def integration_samples
        Integration.group(:system_type, :active).count.map do |(sys, act), val|
          [ { system_type: sys, active: act.to_s }, val ]
        end
      end

      def job_samples
        Job.group(:status).count.map { |st, val| [ { status: st }, val ] }
      end

      def active_agent_tokens_count
        AgentToken.where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current).count
      end

      def append_http_metrics(lines, snapshot)
        req_samples = snapshot[:http_requests].map do |(method, status, controller, action), val|
          [ { method: method, status: status, controller: controller, action: action }, val ]
        end
        sum_samples = snapshot[:http_duration_sum].map do |(method, controller, action), val|
          [ { method: method, controller: controller, action: action }, val.round(6) ]
        end
        cnt_samples = snapshot[:http_duration_count].map do |(method, controller, action), val|
          [ { method: method, controller: controller, action: action }, val ]
        end

        append_counter(lines, "platform_http_requests_total", "Total de requisições HTTP atendidas pela API", req_samples)
        append_counter(lines, "platform_http_request_duration_seconds_sum", "Tempo acumulado de requisições HTTP em segundos", sum_samples)
        append_counter(lines, "platform_http_request_duration_seconds_count", "Quantidade de requisições HTTP medidas", cnt_samples)
      end

      def append_active_job_metrics(lines, snapshot)
        exec_samples = snapshot[:job_executions].map do |(job_class, status), val|
          [ { job: job_class, status: status }, val ]
        end
        sum_samples = snapshot[:job_duration_sum].map { |(job_class), val| [ { job: job_class }, val.round(6) ] }
        cnt_samples = snapshot[:job_duration_count].map { |(job_class), val| [ { job: job_class }, val ] }

        append_counter(lines, "platform_active_job_executions_total", "Total de execuções de jobs em background", exec_samples)
        append_counter(lines, "platform_active_job_duration_seconds_sum", "Duração acumulada de jobs em segundos", sum_samples)
        append_counter(lines, "platform_active_job_duration_seconds_count", "Quantidade de execuções de jobs medidas", cnt_samples)
      end

      def append_gauge(lines, name, help, samples)
        append_metric(lines, name, "gauge", help, samples)
      end

      def append_counter(lines, name, help, samples)
        append_metric(lines, name, "counter", help, samples)
      end

      def append_metric(lines, name, type, help, samples)
        lines << "# HELP #{name} #{help}"
        lines << "# TYPE #{name} #{type}"
        samples.each do |labels, value|
          lines << "#{name}#{format_labels(labels)} #{value}"
        end
      end

      def format_labels(labels)
        return "" if labels.blank?

        pairs = labels.map { |k, v| "#{k}=\"#{escape_label(v)}\"" }.join(",")
        "{#{pairs}}"
      end

      def escape_label(value)
        value.to_s.gsub("\\", "\\\\").gsub('"', '\"').gsub("\n", "\\n")
      end
    end
  end
end
