# app/controllers/api/v1/connectors_controller.rb
# Expõe o catálogo declarativo de conectores registrados no `ConnectorRegistry`.
class Api::V1::ConnectorsController < Api::V1::AdminBaseController
  # GET /api/v1/connectors
  #
  # @return [JSON] lista de conectores com metadados e schemas de credenciais
  def index
    render json: ConnectorRegistry.catalog
  end
end
