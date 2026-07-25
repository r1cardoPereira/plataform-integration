# app/controllers/api/v1/integrations_controller.rb
class Api::V1::IntegrationsController < Api::V1::AdminBaseController
  # GET /api/v1/integrations
  def index
    integrations = Integration
      .joins(:project)
      .where(projects: { customer_id: current_customer.id })
      .order(created_at: :desc)

    render json: integrations.map { |i|
      {
        id:          i.id,
        name:        i.name,
        system_type: i.system_type,
        active:      i.active,
        project_id:  i.project_id,
        created_at:  i.created_at
        # credentials propositalmente omitidas da listagem
      }
    }
  end

  # POST /api/v1/integrations
  def create
    project = current_customer.projects.find_by(id: params.dig(:integration, :project_id))

    unless project
      return render json: { error: "Projeto não encontrado ou não pertence ao seu tenant." },
                    status: :not_found
    end

    integration = project.integrations.build(
      name:        integration_params[:name],
      system_type: integration_params[:system_type],
      active:      true
    )
    integration.credentials = integration_params[:credentials].to_unsafe_h

    if integration.save
      render json: { id: integration.id, name: integration.name, system_type: integration.system_type },
             status: :created
    else
      render json: { error: "Falha na validação", messages: integration.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  private

  def integration_params
    params.require(:integration).permit(:name, :system_type, :project_id, credentials: {})
  end
end
