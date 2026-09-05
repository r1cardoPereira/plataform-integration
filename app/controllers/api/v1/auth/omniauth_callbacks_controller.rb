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

          if @user.persisted?
            token = request.env["warden-jwt_auth.token"] || Warden::JWTAuth::UserEncoder.new.call(@user, :user, nil).first
            response.headers["Authorization"] = "Bearer #{token}"

            frontend_url = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
            redirect_to "#{frontend_url}?token=#{token}&email=#{CGI.escape(@user.email)}", allow_other_host: true
          else
            render json: { error: "Não foi possível autenticar via #{kind}." }, status: :unprocessable_entity
          end
        end
      end
    end
  end
end
