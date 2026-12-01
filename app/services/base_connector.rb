# app/services/base_connector.rb
# Classe base abstrata (Template Method) para todos os conectores de destino.
# Subclasses declaram metadados e campos de credenciais via DSL de classe e implementam
# `execute_delivery` (e opcionalmente `perform_connection_test`).
class BaseConnector
  MASK_PLACEHOLDER = "••••••••".freeze

  attr_reader :integration, :payload, :job_log

  class << self
    def inherited(subclass)
      super
      subclass.instance_variable_set(:@credential_fields, credential_fields.map(&:dup))
    end

    # Define ou retorna a chave identificadora única do conector (ex: "webhook", "supabase").
    #
    # @param value [String, Symbol, nil] chave do conector
    # @return [String, nil]
    def connector_key(value = nil)
      if value.nil?
        @connector_key
      else
        @connector_key = value.to_s
      end
    end

    # Define ou retorna o nome amigável exibido na UI e no catálogo.
    #
    # @param value [String, nil] rótulo do conector
    # @return [String]
    def connector_label(value = nil)
      if value.nil?
        @connector_label || @connector_key&.titleize || name
      else
        @connector_label = value.to_s
      end
    end

    # Define ou retorna a descrição resumida do conector.
    #
    # @param value [String, nil] descrição em texto
    # @return [String]
    def connector_description(value = nil)
      if value.nil?
        @connector_description.to_s
      else
        @connector_description = value.to_s
      end
    end

    # Define ou retorna a categoria do conector (generic, database, messaging, crm, erp).
    #
    # @param value [String, nil] categoria
    # @return [String]
    def connector_category(value = nil)
      if value.nil?
        @connector_category || "generic"
      else
        @connector_category = value.to_s
      end
    end

    # Define ou retorna os tipos de autenticação aceitos pelo conector.
    #
    # @param types [Array<String>, nil] lista de tipos (ex: ["api_key", "oauth2"])
    # @return [Array<String>]
    def connector_auth_types(types = nil)
      if types.nil?
        @connector_auth_types || [ "api_key" ]
      else
        @connector_auth_types = Array(types).map(&:to_s)
      end
    end

    # Declara um campo de credencial/configuração exposto no catálogo `/api/v1/connectors`.
    #
    # @param name [Symbol, String] identificador da chave em `credentials`
    # @param label [String] rótulo amigável para formulário
    # @param type [String] tipo de input (text, url, password, select, json)
    # @param required [Boolean] indica se o campo é obrigatório
    # @param secret [Boolean] quando true, o valor é mascarado na serialização HTTP
    # @param placeholder [String, nil] exemplo de preenchimento
    # @param default [String, nil] valor padrão sugerido
    # @param options [Array<String, Hash>, nil] opções válidas quando `type == "select"`
    # @param help [String, nil] texto auxiliar de orientação
    # @param visible_when [Hash, nil] regra condicional de exibição (ex: { field: "auth_strategy", equals: "refresh_token" })
    # @return [Array<Hash>]
    def credential_field(name, label:, type: "text", required: false, secret: false, placeholder: nil, default: nil, options: nil, help: nil, visible_when: nil)
      field = {
        name: name.to_s,
        label: label,
        type: type.to_s,
        required: required,
        secret: secret
      }
      field[:placeholder] = placeholder if placeholder
      field[:default] = default if default
      field[:options] = options if options
      field[:help] = help if help
      field[:visible_when] = visible_when if visible_when

      credential_fields << field
    end

    # Lista de campos declarados para este conector.
    #
    # @return [Array<Hash>]
    def credential_fields
      @credential_fields ||= []
    end

    # Metadados completos do conector serializáveis em JSON.
    #
    # @return [Hash]
    def metadata
      {
        key: connector_key,
        label: connector_label,
        description: connector_description,
        category: connector_category,
        auth_types: connector_auth_types,
        credential_fields: credential_fields
      }
    end

    # Nomes dos campos marcados como secretos no schema do conector.
    #
    # @return [Array<String>]
    def secret_field_names
      credential_fields.select { |field| field[:secret] }.map { |field| field[:name].to_s }
    end

    # Retorna cópia das credenciais com campos secretos não-vazios substituídos por máscara.
    #
    # @param creds [Hash] credenciais descriptografadas
    # @return [Hash]
    def mask_credentials(creds)
      return {} unless creds.is_a?(Hash)

      secrets = secret_field_names
      creds.each_with_object({}) do |(key, value), masked|
        key_str = key.to_s
        if secrets.include?(key_str) && value.present?
          masked[key_str] = MASK_PLACEHOLDER
        else
          masked[key_str] = value
        end
      end
    end

    # Mescla credenciais recebidas em uma atualização preservando segredos mascarados ou em branco.
    #
    # @param existing_creds [Hash] credenciais atuais persistidas
    # @param incoming_creds [Hash] novas credenciais enviadas pelo cliente
    # @return [Hash]
    def merge_credentials(existing_creds, incoming_creds)
      existing = existing_creds.is_a?(Hash) ? existing_creds.transform_keys(&:to_s) : {}
      incoming = incoming_creds.is_a?(Hash) ? incoming_creds.transform_keys(&:to_s) : {}
      secrets = secret_field_names

      merged = existing.dup
      incoming.each do |key, value|
        if secrets.include?(key) && (value.blank? || value == MASK_PLACEHOLDER)
          next
        end

        merged[key] = value
      end
      merged
    end
  end

  # Inicializa o conector com integração, payload transformado e log de job opcional.
  #
  # @param integration [Integration] integração destino configurada no projeto
  # @param payload [Hash, Object] payload transformado pelo MappingEngine
  # @param job_log [Job, nil] registro de execução para atualização de status
  def initialize(integration, payload = {}, job_log = nil)
    @integration = integration
    @payload = payload
    @job_log = job_log
  end

  # Método mestre protegido por tratamento de exceções global.
  #
  # @return [Boolean] true em sucesso, false em falha capturada
  # @raise [NotImplementedError] quando a subclasse não implementa `execute_delivery`
  def deliver!
    job_log.update!(status: "running") if job_log.present?

    response_message = execute_delivery

    handle_success(response_message || "Dados transmitidos com sucesso.")
  rescue NotImplementedError => e
    handle_failure("Erro de Infraestrutura: #{e.message}")
    raise e
  rescue StandardError => e
    handle_failure("Falha de Rede/Conector: #{e.message}")
  end

  # Executa o teste de conexão/handshake com o destino sem gravar Job de entrega.
  #
  # @return [Hash] resultado estruturado contendo :success, :message e :details
  def test_connection!
    perform_connection_test
  rescue StandardError => e
    {
      success: false,
      message: "Falha na comunicação com servidor externo: #{e.message}",
      details: { error: e.message }
    }
  end

  protected

  # Assinatura obrigatória de entrega implementada por cada subclasse.
  #
  # @return [String] mensagem resumida do resultado da entrega
  # @raise [NotImplementedError] se não sobrescrito pela subclasse
  def execute_delivery
    raise NotImplementedError, "A classe #{self.class.name} deve implementar o método protegido '#{__method__}'"
  end

  # Assinatura opcional para validação ativa da conexão com o sistema externo.
  #
  # @return [Hash] mapa com :success, :message e :details
  def perform_connection_test
    {
      success: false,
      message: "Teste de conexão não implementado para #{self.class.connector_label}.",
      details: {}
    }
  end

  # Helpers utilitários compartilhados por todos os conectores.
  #
  # @return [Hash]
  def credentials
    @integration.encrypted_credentials || {}
  end

  # Extrai o corpo efetivo de dados do payload transformado (removendo metadados internos).
  #
  # @return [Object]
  def extracted_data_payload
    if payload.is_a?(Hash) && (payload.key?(:data) || payload.key?("data"))
      payload[:data] || payload["data"]
    elsif payload.is_a?(Hash)
      payload.except(:target_object, "target_object")
    else
      payload
    end
  end

  private

  def handle_success(message)
    job_log.update!(status: "success", error_message: message.truncate(250)) if job_log.present?
    true
  end

  def handle_failure(error_message)
    job_log.update!(status: "failed", error_message: error_message.truncate(250)) if job_log.present?
    false
  end
end
