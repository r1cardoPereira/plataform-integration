# app/services/connector_registry.rb
# Registro central e descoberta automática de conectores baseados em `BaseConnector`.
# Elimina switch/cases espalhados e expõe o catálogo de schemas para a API e UI.
class ConnectorRegistry
  class UnknownConnectorError < StandardError; end

  BUILTIN_CONNECTOR_NAMES = %w[
    WebhookAdapterConnector
    Connectors::SupabaseConnector
    Connectors::SlackConnector
    SalesforceConnector
    SapConnector
  ].freeze

  FALLBACK_SECRET_KEY_PATTERN = /token|secret|password|key/i

  class << self
    # Registra uma subclasse de `BaseConnector` pela sua `connector_key`.
    #
    # @param connector_class [Class] classe filha de BaseConnector
    # @return [Class]
    # @raise [ArgumentError] se a classe não herdar de BaseConnector ou não definir connector_key
    def register(connector_class)
      unless connector_class.is_a?(Class) && connector_class <= BaseConnector
        raise ArgumentError, "#{connector_class} deve herdar de BaseConnector"
      end

      key = connector_class.connector_key.to_s.strip
      raise ArgumentError, "#{connector_class.name} deve definir connector_key" if key.empty?

      registry[key] = connector_class
    end

    # Limpa o registro em memória (uso exclusivo em suítes de teste).
    #
    # @return [void]
    def reset!
      @registry = {}
      @loaded = false
    end

    # Garante que conectores built-in e arquivos em `app/services/connectors/*_connector.rb` estejam carregados.
    #
    # @return [void]
    def ensure_loaded!
      return if @loaded

      BUILTIN_CONNECTOR_NAMES.each do |klass_name|
        klass = klass_name.safe_constantize
        register(klass) if klass && klass < BaseConnector && klass.connector_key.present?
      end

      discover_plugin_connectors!
      @loaded = true
    end

    # Lista as chaves registradas (ex: ["webhook", "supabase", "slack", "salesforce", "sap"]).
    #
    # @return [Array<String>]
    def keys
      ensure_loaded!
      registry.keys
    end

    # Verifica se uma chave de conector está registrada.
    #
    # @param key [String, Symbol] identificador do conector
    # @return [Boolean]
    def registered?(key)
      ensure_loaded!
      registry.key?(key.to_s)
    end

    # Busca a classe de conector correspondente à chave informada.
    #
    # @param key [String, Symbol] identificador do conector
    # @return [Class]
    # @raise [UnknownConnectorError] quando o conector não está registrado
    def fetch(key)
      ensure_loaded!
      registry.fetch(key.to_s)
    rescue KeyError
      raise UnknownConnectorError, "system_type desconhecido: '#{key}'"
    end

    # Retorna o catálogo completo de metadados e campos de credenciais de todos os conectores.
    #
    # @return [Array<Hash>]
    def catalog
      ensure_loaded!
      registry.values.map(&:metadata)
    end

    # Instancia o conector adequado para a integração fornecida.
    #
    # @param integration [Integration] integração configurada
    # @param payload [Hash, Object] payload transformado
    # @param job_log [Job, nil] registro de job opcional
    # @return [BaseConnector]
    # @raise [UnknownConnectorError] se `integration.system_type` for inválido
    def build(integration, payload = {}, job_log = nil)
      fetch(integration.system_type).new(integration, payload, job_log)
    end

    # Mascara credenciais usando o schema do conector ou fallback por nome de chave.
    #
    # @param system_type [String, Symbol] chave do conector
    # @param creds [Hash] credenciais armazenadas
    # @return [Hash]
    def mask_credentials(system_type, creds)
      return {} unless creds.is_a?(Hash)

      if registered?(system_type)
        fetch(system_type).mask_credentials(creds)
      else
        creds.each_with_object({}) do |(key, value), masked|
          key_str = key.to_s
          if key_str.match?(FALLBACK_SECRET_KEY_PATTERN) && value.present?
            masked[key_str] = BaseConnector::MASK_PLACEHOLDER
          else
            masked[key_str] = value
          end
        end
      end
    end

    # Mescla credenciais preservando segredos existentes quando mascarados/em branco.
    #
    # @param system_type [String, Symbol] chave do conector
    # @param existing_creds [Hash] credenciais atuais
    # @param incoming_creds [Hash] credenciais recebidas
    # @return [Hash]
    def merge_credentials(system_type, existing_creds, incoming_creds)
      if registered?(system_type)
        fetch(system_type).merge_credentials(existing_creds, incoming_creds)
      else
        existing = existing_creds.is_a?(Hash) ? existing_creds.transform_keys(&:to_s) : {}
        incoming = incoming_creds.is_a?(Hash) ? incoming_creds.transform_keys(&:to_s) : {}
        existing.merge(incoming)
      end
    end

    private

    def registry
      @registry ||= {}
    end

    def discover_plugin_connectors!
      pattern = Rails.root.join("app/services/connectors/*_connector.rb")
      Dir.glob(pattern).sort.each do |file_path|
        base_name = File.basename(file_path, ".rb")
        klass = "Connectors::#{base_name.camelize}".safe_constantize
        register(klass) if klass && klass < BaseConnector && klass.connector_key.present?
      end
    end
  end
end
