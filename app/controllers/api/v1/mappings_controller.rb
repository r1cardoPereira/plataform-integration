# app/controllers/api/v1/mappings_controller.rb
class Api::V1::MappingsController < Api::V1::AdminBaseController
  before_action :set_mapping, only: [ :update, :destroy ]

  # GET /api/v1/mappings
  def index
    mappings = Mapping
      .joins(integration: :project)
      .where(projects: { customer_id: current_customer.id })
      .order(created_at: :desc)

    render json: mappings.map { |m| serialize_mapping(m) }
  end

  # POST /api/v1/mappings
  def create
    integration = Integration
      .joins(:project)
      .where(projects: { customer_id: current_customer.id })
      .find_by(id: params.dig(:mapping, :integration_id))

    unless integration
      return render json: { error: "Integração não encontrada ou não pertence ao seu tenant." },
                    status: :not_found
    end

    mapping = integration.mappings.build(mapping_params)

    if mapping.save
      render json: serialize_mapping(mapping), status: :created
    else
      render json: { error: "Falha na validação", messages: mapping.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  # PATCH /api/v1/mappings/:id
  def update
    if @mapping.update(mapping_params)
      render json: serialize_mapping(@mapping)
    else
      render json: { error: "Falha na validação", messages: @mapping.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  # DELETE /api/v1/mappings/:id
  def destroy
    @mapping.destroy!
    render json: { message: "Mapeamento removido com sucesso." }
  end

  private

  def set_mapping
    @mapping = Mapping
      .joins(integration: :project)
      .where(projects: { customer_id: current_customer.id })
      .find_by(id: params[:id])

    render json: { error: "Mapeamento não encontrado." }, status: :not_found unless @mapping
  end

  def mapping_params
    params.require(:mapping).permit(:name, :event_type, rules: {})
  end

  def serialize_mapping(mapping)
    {
      id:             mapping.id,
      name:           mapping.name,
      event_type:     mapping.event_type,
      rules:          mapping.rules,
      integration_id: mapping.integration_id,
      created_at:     mapping.created_at,
      updated_at:     mapping.updated_at
    }
  end
end
