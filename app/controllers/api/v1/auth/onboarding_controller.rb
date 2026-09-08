# app/controllers/api/v1/auth/onboarding_controller.rb
#
# Controller responsável pelo onboarding pós-OAuth.
# Recebe o nome da organização, delega ao OnboardingService
# e retorna os dados do Customer criado e o role do usuário.
#
module Api
  module V1
    module Auth
      class OnboardingController < Api::V1::AdminBaseController
        # Sobrescreve o before_action de onboarding para não criar loop
        skip_before_action :require_onboarding_complete!

        # POST /api/v1/auth/onboarding
        #
        # Parâmetros:
        #   organization_name [String] — nome da organização do usuário
        #
        # Retorna:
        #   201 Created com customer e user.role em caso de sucesso
        #   422 Unprocessable Entity com erros em caso de falha
        def create
          result = OnboardingService.call(
            user:              current_user,
            organization_name: onboarding_params[:organization_name]
          )

          if result.success?
            render json: {
              message:  "Onboarding concluído com sucesso.",
              customer: {
                id:   result.customer.id,
                name: result.customer.name,
                slug: result.customer.slug
              },
              user: {
                id:    current_user.id,
                email: current_user.email,
                role:  current_user.role
              }
            }, status: :created
          else
            render json: {
              error:    "Falha no onboarding.",
              messages: result.errors
            }, status: :unprocessable_entity
          end
        end

        private

        def onboarding_params
          params.require(:onboarding).permit(:organization_name)
        end
      end
    end
  end
end
