# app/controllers/api/v1/auth/omniauth_callbacks_controller.rb
module Api
  module V1
    module Auth
      class OmniauthCallbacksController < Devise::OmniauthCallbacksController
        respond_to :json

        def google_oauth2
          handle_social_login("Google")
        end

        def github
          handle_social_login("GitHub")
        end

        private

        def handle_social_login(kind)
          auth = request.env["omniauth.auth"]
          unless auth
            render json: { error: "Falha na autenticação via #{kind}." }, status: :unprocessable_entity
            return
          end

          @user = User.from_omniauth(auth)

          unless @user.persisted?
            render json: { error: "Não foi possível autenticar via #{kind}." }, status: :unprocessable_entity
            return
          end

          token = request.env["warden-jwt_auth.token"] ||
                  Warden::JWTAuth::UserEncoder.new.call(@user, :user, nil).first
          response.headers["Authorization"] = "Bearer #{token}"

          onboarding_done = @user.onboarding_complete?

          origin_url = request.env["omniauth.origin"]
          target_frontend = if origin_url.present? && origin_url.start_with?("http")
                              begin
                                uri = URI.parse(origin_url)
                                port_part = [80, 443].include?(uri.port) ? "" : ":#{uri.port}"
                                "#{uri.scheme}://#{uri.host}#{port_part}"
                              rescue URI::InvalidURIError
                                nil
                              end
                            end
          target_frontend ||= ENV["FRONTEND_URL"].presence || "https://plataform-integration.vercel.app"

          redirect_to "#{target_frontend}?token=#{token}&onboarding_required=#{!onboarding_done}", allow_other_host: true
        end
      end
    end
  end
end
