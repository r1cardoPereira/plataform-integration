# app/services/observability/metrics_store.rb
module Observability
  # Armazenamento em memória thread-safe de contadores HTTP e ActiveJob
  # coletados via ActiveSupport::Notifications para exposição Prometheus.
  class MetricsStore
    @mutex = Mutex.new
    @http_requests = Hash.new(0)
    @http_duration_sum = Hash.new(0.0)
    @http_duration_count = Hash.new(0)
    @job_executions = Hash.new(0)
    @job_duration_sum = Hash.new(0.0)
    @job_duration_count = Hash.new(0)

    class << self
      # Registra métrica de uma requisição HTTP atendida por controller Rails.
      #
      # @param method [String] método HTTP (GET, POST, etc.)
      # @param status [Integer, String] código HTTP de resposta
      # @param controller [String] nome do controller
      # @param action [String] nome da action
      # @param duration_seconds [Float] latência em segundos
      # @return [void]
      def record_http(method:, status:, controller:, action:, duration_seconds:)
        req_key = [ method.to_s.upcase, status.to_s, controller.to_s, action.to_s ]
        dur_key = [ method.to_s.upcase, controller.to_s, action.to_s ]
        elapsed = duration_seconds.to_f

        @mutex.synchronize do
          @http_requests[req_key] += 1
          @http_duration_sum[dur_key] += elapsed
          @http_duration_count[dur_key] += 1
        end
      end

      # Registra execução e duração de um job ActiveJob.
      #
      # @param job_class [String] classe do job executado
      # @param status [String] status final ("success" ou "failed")
      # @param duration_seconds [Float] duração em segundos
      # @return [void]
      def record_job(job_class:, status:, duration_seconds:)
        exec_key = [ job_class.to_s, status.to_s ]
        dur_key = [ job_class.to_s ]
        elapsed = duration_seconds.to_f

        @mutex.synchronize do
          @job_executions[exec_key] += 1
          @job_duration_sum[dur_key] += elapsed
          @job_duration_count[dur_key] += 1
        end
      end

      # Retorna cópia consistente dos contadores acumulados.
      #
      # @return [Hash] snapshot imutável para renderização
      def snapshot
        @mutex.synchronize do
          {
            http_requests: @http_requests.dup,
            http_duration_sum: @http_duration_sum.dup,
            http_duration_count: @http_duration_count.dup,
            job_executions: @job_executions.dup,
            job_duration_sum: @job_duration_sum.dup,
            job_duration_count: @job_duration_count.dup
          }
        end
      end

      # Zera todos os contadores em memória (uso em testes unitários).
      #
      # @return [void]
      def reset!
        @mutex.synchronize do
          @http_requests.clear
          @http_duration_sum.clear
          @http_duration_count.clear
          @job_executions.clear
          @job_duration_sum.clear
          @job_duration_count.clear
        end
      end
    end
  end
end
