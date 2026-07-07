# app/services/data_transformer.rb
require "date"

class DataTransformer
  def self.apply(value, transformation_type, options = {})
    return nil if value.nil?

    case transformation_type.to_s.downcase.strip
    when "uppercase"
      value.to_s.upcase
    when "lowercase"
      value.to_s.downcase
    when "format_date"
      format_date(value, options[:format] || options["format"] || "%Y-%m-%d")
    when "integer", "to_i"
      value.to_i
    when "truncate"
      limit = options[:limit] || options["limit"] || 30
      value.to_s.truncate(limit)
    else
      # Se a transformação não for reconhecida, devolve o dado original por segurança
      value
    end
  rescue StandardError => e
    # Blindagem: se o dado for bizarro ou impossível de converter (ex: formatar "banana" como data),
    # devolvemos o valor bruto para evitar quebras no pipeline de transmissão
    Rails.logger.warn("[DataTransformer] Falha ao aplicar #{transformation_type}: #{e.message}")
    value
  end

  private

  def self.format_date(value, format_string)
    # Deteta se já é um objeto de tempo ou faz o parse seguro da string
    parsed_date = if value.is_a?(Time) || value.is_a?(Date) || value.is_a?(DateTime)
                    value
    else
                    DateTime.parse(value.to_s)
    end
    parsed_date.strftime(format_string)
  end
end
