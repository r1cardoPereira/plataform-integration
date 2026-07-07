# app/services/payload_extractor.rb
class PayloadExtractor
  def initialize(payload)
    # Garante que chaves em String ou Symbol funcionem da mesma forma
    @payload = payload.respond_to?(:with_indifferent_access) ? payload.with_indifferent_access : payload
  end

  # Extrai um único valor usando Dot-Notation de forma segura
  # Exemplo: value_at("order.customer.email")
  def value_at(path)
    return nil if path.blank?

    # Transforma "order.customer.id" em ["order", "customer", "id"]
    keys = path.to_s.split(".")

    # Navega pelo hash de forma segura usando a DSL nativa do Ruby
    @payload.dig(*keys)
  rescue TypeError, NoMethodError
    # Caso encontre um valor nulo no meio do caminho, retorna nil sem quebrar a aplicação
    nil
  end

  # Extrai múltiplos campos em lote com base num contrato de mapeamento (DSL)
  # Exemplo de regras: [{ source: "user.id", target: "external_id" }]
  def extract_by_rules(rules)
    return {} unless rules.is_a?(Array)

    {}.tap do |result|
      rules.each do |rule|
        source = rule[:source] || rule["source"]
        target = rule[:target] || rule["target"]

        next if source.blank? || target.blank?

        # Aplica a extração e mapeia para a nova chave de saída
        result[target.to_s] = value_at(source)
      end
    end
  end
end
