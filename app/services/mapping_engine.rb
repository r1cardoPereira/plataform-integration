# app/services/mapping_engine.rb
class MappingEngine
  def initialize(event)
    @event     = event
    @project   = event.project
    @payload   = event.payload
    @extractor = PayloadExtractor.new(@payload)
  end

  def execute!
    # 1. Busca todos os mapeamentos ativos para este event_type dentro do projeto
    mappings = Mapping.joins(:integration)
                      .where(integrations: { project_id: @project.id, active: true })
                      .where(event_type: @event.event_type)

    if mappings.empty?
      # Sem mapeamentos, nada a processar — o ProcessEventJob via EventLifecycleManager
      # irá registrar o estado final com auditoria
      return []
    end

    processed_outputs = []

    mappings.each do |mapping|
      # 2. Executa a transformação baseada nas regras do JSONB
      target_payload = transform_payload(mapping.rules)

      # 3. Valida o payload transformado antes de enfileirar a entrega
      #    Erros de validação são registrados mas não bloqueiam os outros mapeamentos
      validator = TargetPayloadValidator.new(target_payload[:data], mapping.rules)
      unless validator.validate!
        Rails.logger.warn(
          "[MappingEngine] Payload inválido para mapping_id=#{mapping.id}: #{validator.errors.join('; ')}"
        )
        # Modos de falha documentados: campo obrigatório ausente, tipo errado, excede max_length
        # Não propaga exceção — registra e pula este mapeamento para não afetar os demais
        next
      end

      processed_outputs << { mapping_id: mapping.id, payload: target_payload }
    end

    # Retorna os payloads processados para o ProcessEventJob orquestrar a entrega
    processed_outputs
  rescue StandardError => e
    # Propaga o erro para o ProcessEventJob, que chamará EventLifecycleManager.finalize! com FAILED
    raise e
  end

  private

  def transform_payload(rules)
    transformed_fields = {}
    fields_rules = rules["fields"] || []

    fields_rules.each do |rule|
      source_path    = rule["source"]    # Ex: 'driver.name'
      target_key     = rule["target"]    # Ex: 'LastName'
      transform_type = rule["transform"] # Ex: 'UPPERCASE'

      # Extrai o valor do JSON original resolvendo os nós aninhados usando PayloadExtractor
      raw_value = @extractor.value_at(source_path)

      # Aplica a transformação dinâmica usando DataTransformer
      transformed_fields[target_key] = DataTransformer.apply(raw_value, transform_type, rule["options"] || {})
    end

    # Retorna o payload estruturado junto com o objeto final de destino (ex: 'Lead')
    {
      target_object: rules["target_object"],
      data: transformed_fields
    }
  end
end
