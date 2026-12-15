# app/services/connectors/supabase_connector.rb
require "net/http"
require "uri"

module Connectors
  # Conector oficial para escrita direta (INSERT / UPSERT) em tabelas PostgreSQL
  # expostas via Supabase PostgREST API por tenant.
  class SupabaseConnector < BaseConnector
    IDENTIFIER_REGEX = /\A[a-zA-Z_][a-zA-Z0-9_]*\z/
    ALLOWED_WRITE_MODES = %w[insert upsert].freeze

    connector_key "supabase"
    connector_label "Supabase (PostgREST)"
    connector_category "database"
    connector_description "Insere ou faz upsert de eventos transformados diretamente em tabelas PostgreSQL do Supabase do tenant."
    connector_auth_types [ "api_key" ]

    credential_field :project_url,
                     label: "URL do Projeto Supabase",
                     type: "url",
                     required: true,
                     placeholder: "https://seu-projeto.supabase.co"
    credential_field :api_key,
                     label: "API Key (service_role ou anon)",
                     type: "password",
                     required: true,
                     secret: true,
                     placeholder: "eyJhbGciOiJIUzI1NiIs..."
    credential_field :table,
                     label: "Tabela de Destino",
                     type: "text",
                     required: true,
                     placeholder: "incoming_events"
    credential_field :write_mode,
                     label: "Modo de Escrita",
                     type: "select",
                     default: "insert",
                     options: [
                       { value: "insert", label: "INSERT (Novo Registro)" },
                       { value: "upsert", label: "UPSERT (Merge por Conflito)" }
                     ]
    credential_field :on_conflict,
                     label: "Coluna de Conflito (Upsert)",
                     type: "text",
                     visible_when: { field: "write_mode", equals: "upsert" },
                     placeholder: "external_id",
                     help: "Coluna única usada quando o modo de escrita é upsert"
    credential_field :schema,
                     label: "Schema PostgreSQL",
                     type: "text",
                     default: "public",
                     placeholder: "public"

    protected

    # Envia o payload transformado para a tabela configurada via PostgREST.
    #
    # @return [String] confirmação da operação INSERT ou UPSERT
    # @raise [StandardError] se credenciais/identificadores forem inválidos ou HTTP falhar
    def execute_delivery
      config = validated_config!
      write_mode = config[:write_mode]

      endpoint = "#{config[:project_url]}/rest/v1/#{config[:table]}"
      if write_mode == "upsert" && config[:on_conflict].present?
        endpoint = "#{endpoint}?on_conflict=#{URI.encode_www_form_component(config[:on_conflict])}"
      end

      uri = OutboundUrlGuard.validate!(endpoint)
      http = build_http(uri)

      request = Net::HTTP::Post.new(uri.request_uri)
      request["Content-Type"] = "application/json"
      request["apikey"] = config[:api_key]
      request["Authorization"] = "Bearer #{config[:api_key]}"
      request["Prefer"] = write_mode == "upsert" ? "resolution=merge-duplicates,return=representation" : "return=representation"
      request["Content-Profile"] = config[:schema] if config[:schema] != "public"
      request.body = extracted_data_payload.to_json

      response = http.request(request)

      if response.code.to_i.between?(200, 299)
        "Supabase #{write_mode.upcase} sucesso (HTTP #{response.code}) na tabela '#{config[:table]}'."
      else
        raise StandardError, "Erro Supabase PostgREST (HTTP #{response.code}): #{response.body.to_s.truncate(200)}"
      end
    end

    # Valida conectividade e permissão de leitura na tabela Supabase configurada.
    #
    # @return [Hash] status, mensagem e detalhes HTTP
    def perform_connection_test
      config = validated_config!
      endpoint = "#{config[:project_url]}/rest/v1/#{config[:table]}?select=*&limit=1"
      uri = OutboundUrlGuard.validate!(endpoint)
      http = build_http(uri)

      request = Net::HTTP::Get.new(uri.request_uri)
      request["apikey"] = config[:api_key]
      request["Authorization"] = "Bearer #{config[:api_key]}"
      request["Accept-Profile"] = config[:schema] if config[:schema] != "public"

      response = http.request(request)
      ok = response.code.to_i.between?(200, 299)

      {
        success: ok,
        message: ok ? "Conexão Supabase validada na tabela '#{config[:table]}' (HTTP #{response.code})." : "Falha ao consultar tabela '#{config[:table]}' no Supabase (HTTP #{response.code}).",
        details: {
          project_url: config[:project_url],
          table: config[:table],
          schema: config[:schema],
          http_code: response.code
        }
      }
    end

    private

    def validated_config!
      project_url = credentials["project_url"].to_s.strip.chomp("/")
      api_key     = credentials["api_key"].to_s.strip
      table       = credentials["table"].to_s.strip
      schema      = credentials["schema"].to_s.strip.presence || "public"
      write_mode  = credentials["write_mode"].to_s.downcase.strip.presence || "insert"
      on_conflict = credentials["on_conflict"].to_s.strip

      raise StandardError, "Supabase Project URL ausente." if project_url.blank?
      raise StandardError, "Supabase API Key ausente." if api_key.blank?
      raise StandardError, "Tabela Supabase ausente." if table.blank?
      raise StandardError, "Nome de tabela inválido: '#{table}'." unless table.match?(IDENTIFIER_REGEX)
      raise StandardError, "Schema PostgreSQL inválido: '#{schema}'." unless schema.match?(IDENTIFIER_REGEX)
      raise StandardError, "Modo de escrita Supabase inválido: '#{write_mode}'." unless ALLOWED_WRITE_MODES.include?(write_mode)

      if on_conflict.present? && !on_conflict.match?(IDENTIFIER_REGEX)
        raise StandardError, "Coluna on_conflict inválida: '#{on_conflict}'."
      end

      {
        project_url: project_url,
        api_key: api_key,
        table: table,
        schema: schema,
        write_mode: write_mode,
        on_conflict: on_conflict
      }
    end

    def build_http(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = 5
      http.read_timeout = 7
      http
    end
  end
end
