# lib/generators/connector/connector_generator.rb
# Gerador Rails para criar novos conectores plugáveis em 1 comando:
#   bin/rails generate connector discord
class ConnectorGenerator < Rails::Generators::NamedBase
  source_root File.expand_path("templates", __dir__)

  desc "Gera um novo conector plugável em app/services/connectors/ e seu spec RSpec correspondente."

  # Cria a classe do conector e o arquivo de testes unitários.
  #
  # @return [void]
  def create_connector_files
    template "connector.rb.tt", File.join("app/services/connectors", "#{file_name}_connector.rb")
    template "connector_spec.rb.tt", File.join("spec/services/connectors", "#{file_name}_connector_spec.rb")
  end
end
