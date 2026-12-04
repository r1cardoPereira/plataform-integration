# app/controllers/api/v1/oauth_integrations_controller.rb
require "base64"
require "json"
require "net/http"

module Api
  module V1
    class OauthIntegrationsController < Api::V1::AdminBaseController
      skip_before_action :authenticate_user_jwt!, only: [ :callback ]
      skip_before_action :require_onboarding_complete!, only: [ :callback ]
      before_action :set_integration, only: [ :authorize_url ]
      rescue_from ActiveRecord::RecordNotFound, with: :render_integration_not_found

      # GET /api/v1/integrations/:id/oauth/authorize
      def authorize_url
        redirect_uri = "#{request.base_url}/api/v1/integrations/oauth/#{@integration.system_type}/callback"
        state = Base64.strict_encode64({ integration_id: @integration.id }.to_json)

        url = case @integration.system_type
        when "salesforce"
          host = @integration.instance_url.presence || "https://login.salesforce.com"
          "#{host.chomp('/')}/services/oauth2/authorize?response_type=code&client_id=#{@integration.oauth_client_id}&redirect_uri=#{CGI.escape(redirect_uri)}&state=#{state}"
        when "sap"
          host = @integration.instance_url.presence || "https://my-sap-instance.com"
          "#{host.chomp('/')}/oauth/authorize?response_type=code&client_id=#{@integration.oauth_client_id}&redirect_uri=#{CGI.escape(redirect_uri)}&state=#{state}"
        else
          nil
        end

        if url
          render json: { url: url }, status: :ok
        else
          render json: { error: "Sistema não suporta OAuth2." }, status: :unprocessable_entity
        end
      end

      # GET /api/v1/integrations/oauth/:provider/callback
      def callback
        code = params[:code]
        state_param = params[:state]
        provider = params[:provider]

        state_data = JSON.parse(Base64.decode64(state_param)) rescue {}
        integration = Integration.find_by(id: state_data["integration_id"])

        unless integration && code.present?
          render json: { error: "Parâmetros OAuth inválidos." }, status: :bad_request
          return
        end

        redirect_uri = "#{request.base_url}/api/v1/integrations/oauth/#{provider}/callback"
        success = exchange_code_for_token(integration, provider, code, redirect_uri)

        frontend_url = ENV["FRONTEND_URL"].presence ||
                       ((Rails.env.development? || Rails.env.test?) ? "http://localhost:3001" : request.base_url)
        if success
          redirect_to "#{frontend_url}/integrations?status=oauth_success&integration_id=#{integration.id}", allow_other_host: true
        else
          redirect_to "#{frontend_url}/integrations?status=oauth_error&integration_id=#{integration.id}", allow_other_host: true
        end
      end

      private

      def set_integration
        @integration = Integration
          .joins(:project)
          .where(projects: { customer_id: current_customer.id })
          .find(params[:id])
      end

      def render_integration_not_found
        render json: { error: "Integração não encontrada." }, status: :not_found
      end

      def exchange_code_for_token(integration, provider, code, redirect_uri)
        case provider
        when "salesforce"
          host = integration.instance_url.presence || "https://login.salesforce.com"
          token_url = "#{host.chomp('/')}/services/oauth2/token"
          res = Net::HTTP.post_form(
            URI(token_url),
            grant_type: "authorization_code",
            client_id: integration.oauth_client_id,
            client_secret: integration.oauth_client_secret,
            redirect_uri: redirect_uri,
            code: code
          )
          if res.is_a?(Net::HTTPSuccess)
            data = JSON.parse(res.body)
            integration.update!(
              oauth_access_token: data["access_token"],
              oauth_refresh_token: data["refresh_token"] || integration.oauth_refresh_token,
              instance_url: data["instance_url"] || integration.instance_url,
              oauth_expires_at: 2.hours.from_now,
              active: true
            )
            true
          else
            false
          end
        when "sap"
          host = integration.instance_url.presence || "https://my-sap-instance.com"
          token_url = "#{host.chomp('/')}/oauth/token"
          uri = URI(token_url)
          req = Net::HTTP::Post.new(uri)
          req.basic_auth(integration.oauth_client_id, integration.oauth_client_secret) if integration.oauth_client_id.present?
          req.set_form_data(
            grant_type: "authorization_code",
            redirect_uri: redirect_uri,
            code: code
          )
          res = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https") { |http| http.request(req) }
          if res.is_a?(Net::HTTPSuccess)
            data = JSON.parse(res.body)
            integration.update!(
              oauth_access_token: data["access_token"],
              oauth_refresh_token: data["refresh_token"] || integration.oauth_refresh_token,
              oauth_expires_at: (data["expires_in"] || 3600).seconds.from_now,
              active: true
            )
            true
          else
            false
          end
        else
          false
        end
      rescue StandardError => e
        Rails.logger.error("[OAuth Exchange Error] #{e.message}")
        false
      end
    end
  end
end
