# app/controllers/api/v1/users_controller.rb
#
# Controller responsável por provisionar usuários vinculados a tenants.
# Requer autenticação JWT e privilégio de Master Admin.
# Delega a lógica de criação ao UserProvisioner service.
#
class Api::V1::UsersController < Api::V1::AdminBaseController
  before_action :require_master_admin!

  # GET /api/v1/users
  def index
    users = User.includes(:customer).order(created_at: :desc)

    render json: users.map { |u|
      {
        id:            u.id,
        email:         u.email,
        role:          u.role,
        customer_id:   u.customer_id,
        customer_name: u.customer&.name || "N/A",
        created_at:    u.created_at
      }
    }
  end

  # POST /api/v1/users
  # Cria um novo usuário vinculado ao customer_id informado no payload.
  def create
    result = UserProvisioner.call(
      customer_id: user_params[:customer_id],
      user_params:  user_params
    )

    if result.success?
      render json: {
        id:          result.user.id,
        email:       result.user.email,
        role:        result.user.role,
        customer_id: result.user.customer_id
      }, status: :created
    else
      render json: {
        error:    "Falha ao provisionar usuário",
        messages: result.errors
      }, status: :unprocessable_entity
    end
  end

  private

  def user_params
    params.require(:user).permit(:email, :password, :role, :customer_id)
  end
end
