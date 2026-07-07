# app/services/target_payload_validator.rb
class TargetPayloadValidator
  attr_reader :errors

  def initialize(payload, validation_rules)
    @payload = payload.respond_to?(:with_indifferent_access) ? payload.with_indifferent_access : payload
    @rules = validation_rules.respond_to?(:with_indifferent_access) ? validation_rules.with_indifferent_access : validation_rules
    @errors = []
  end

  def validate!
    return true if @rules.blank?

    validate_required_fields
    validate_data_types
    validate_max_lengths

    @errors.empty?
  end

  private

  # 1. Valida a presença de campos obrigatórios
  def validate_required_fields
    required_fields = @rules[:required] || @rules["required"] || []
    required_fields.each do |field|
      if @payload[field].nil? || @payload[field].to_s.strip.empty?
        @errors << "O campo obrigatório '#{field}' está ausente ou em branco."
      end
    end
  end

  # 2. Valida o tipo primitivo do dado recebido
  def validate_data_types
    type_rules = @rules[:types] || @rules["types"] || {}
    type_rules.each do |field, expected_type|
      value = @payload[field]
      next if value.nil? # Ignora se for opcional e nulo; a presença é tratada acima

      case expected_type.to_s.downcase
      when "string"
        unless value.is_a?(String)
          @errors << "O campo '#{field}' deveria ser do tipo String, mas recebeu #{value.class}."
        end
      when "integer", "int"
        unless value.is_a?(Integer)
          @errors << "O campo '#{field}' deveria ser do tipo Integer, mas recebeu #{value.class}."
        end
      when "boolean", "bool"
        unless value.is_a?(TrueClass) || value.is_a?(FalseClass)
          @errors << "O campo '#{field}' deveria ser do tipo Boolean, mas recebeu #{value.class}."
        end
      when "array"
        unless value.is_a?(Array)
          @errors << "O campo '#{field}' deveria ser do tipo Array, mas recebeu #{value.class}."
        end
      end
    end
  end

  # 3. Valida limites de tamanho (máscaras de caracteres suportadas por APIs)
  def validate_max_lengths
    length_rules = @rules[:max_lengths] || @rules["max_lengths"] || {}
    length_rules.each do |field, max_size|
      value = @payload[field]
      next if value.nil?

      if value.to_s.length > max_size.to_i
        @errors << "O campo '#{field}' excede o limite máximo de #{max_size} caracteres (comprimento atual: #{value.to_s.length})."
      end
    end
  end
end
