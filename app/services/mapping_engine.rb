# app/services/mapping_engine.rb
class MappingEngine
  def initialize(event)
    @event = event
    @project = event.project
    @payload = event.payload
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
      source_path = rule["source"]   # Ex: 'driver.name'
      target_key = rule["target"]    # Ex: 'LastName'
      transform_type = rule["transform"] # Ex: 'UPPERCASE'

      # Extrai o valor do JSON original resolvendo os nós aninhados
      raw_value = extract_value_by_path(source_path)

      # Aplica a transformação dinâmica
      transformed_fields[target_key] = apply_transformation(raw_value, transform_type)
    end

    # Retorna o payload estruturado junto com o objeto final de destino (ex: 'Lead')
    {
      target_object: rules["target_object"],
      data: transformed_fields
    }
  end

  # Resolve caminhos separados por ponto como "driver.name" dentro do Hash do payload
  def extract_value_by_path(path)
    return nil if path.blank?

    keys = path.split(".").map(&:to_s)
    @payload.dig(*keys)
  rescue StandardError
    nil
  end

  # Motor de Transformações sem código do nosso MVP
  def apply_transformation(value, type)
    return nil if value.nil?

    case type
    when "UPPERCASE"
      value.to_s.upcase
    when "LOWERCASE"
      value.to_s.downcase
    when "FORMAT_DATE"
      # Tenta converter strings de data para o padrão ISO americano YYYY-MM-DD
      Time.parse(value.to_s).strftime("%Y-%m-%d")
    else
      value # Se não houver transformação cadastrada, passa o dado puro
    end
  rescue StandardError
    value # Fallback seguro se a transformação da fórmula falhar
  end
end
