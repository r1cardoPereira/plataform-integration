# app/controllers/api/v1/mappings_controller.rb
class Api::V1::MappingsController < Api::V1::AdminBaseController

  # GET /api/v1/mappings
  def index
    mappings = Mapping
      .joins(integration: :project)
      .where(projects: { customer_id: current_customer.id })
      .order(created_at: :desc)

    render json: mappings.map { |m|
      {
        id:             m.id,
        name:           m.name,
        event_type:     m.event_type,
        rules:          m.rules,
        integration_id: m.integration_id,
        created_at:     m.created_at
      }
    }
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
      render json: { id: mapping.id, name: mapping.name, event_type: mapping.event_type },
             status: :created
    else
      render json: { error: "Falha na validação", messages: mapping.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  private

  def mapping_params
    params.require(:mapping).permit(:name, :event_type, rules: {})
  end
end