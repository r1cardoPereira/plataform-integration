# app/controllers/api/v1/projects_controller.rb
class Api::V1::ProjectsController < Api::V1::AdminBaseController
  # GET /api/v1/projects
  # Retorna apenas os projetos do tenant do usuário logado
  def index
    projects = current_customer.projects.order(created_at: :desc)

    render json: projects.map { |p|
      {
        id:         p.id,
        name:       p.name,
        api_key:    p.api_key,
        created_at: p.created_at
      }
    }
  end

  # POST /api/v1/projects
  def create
    project = current_customer.projects.build(project_params)

    if project.save
      render json: {
        id:      project.id,
        name:    project.name,
        api_key: project.api_key
      }, status: :created
    else
      render json: { error: "Falha na validação", messages: project.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  private

  def project_params
    params.require(:project).permit(:name)
  end
end
