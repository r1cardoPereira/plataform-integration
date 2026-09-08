# app/controllers/api/v1/auth/me_controller.rb
module Api
  module V1
    module Auth
      # Controller responsável por retornar o perfil do usuário autenticado via JWT.
      class MeController < Api::V1::AdminBaseController
        skip_before_action :require_onboarding_complete!

        # Retorna as informações do usuário autenticado no token JWT.
        #
        # Argumentos: nenhum
        # Retorno: JSON com dados do usuário (id, email, role, onboarding_required)
        # Exceções/Erros: 401 Unauthorized se o token for inválido/ausente
        def show
          render json: {
            user: {
              id:                  current_user.id,
              email:               current_user.email,
              role:                current_user.role,
              avatar_url:          current_user.avatar_url,
              customer_id:         current_user.customer_id,
              onboarding_required: !current_user.onboarding_complete?
            }
          }, status: :ok
        end
      end
    end
  end
end
