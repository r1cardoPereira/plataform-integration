# app/services/oauth/token_refresh_service.rb
require 'net/http'
require 'json'

module Oauth
  class TokenRefreshService
    attr_reader :integration

    def initialize(integration)
      @integration = integration
    end

    def call
      return true unless integration.oauth2?
      return true if integration.oauth_expires_at.present? && integration.oauth_expires_at > 5.minutes.from_now

      refresh_token!
    end

    private

    def refresh_token!
      case integration.system_type
      when 'salesforce'
        refresh_salesforce_token
      when 'sap'
        refresh_sap_token
      else
        true
      end
    rescue StandardError => e
      Rails.logger.error("[OAuth Refresh Failure] Integration ID #{integration.id}: #{e.message}")
      integration.update(active: false) rescue nil
      false
    end

    def refresh_salesforce_token
      host = integration.instance_url.presence || 'https://login.salesforce.com'
      token_url = "#{host.chomp('/')}/services/oauth2/token"
      
      response = Net::HTTP.post_form(
        URI(token_url),
        grant_type: 'refresh_token',
        client_id: integration.oauth_client_id,
        client_secret: integration.oauth_client_secret,
        refresh_token: integration.oauth_refresh_token
      )

      if response.is_a?(Net::HTTPSuccess)
        data = JSON.parse(response.body)
        integration.update!(
          oauth_access_token: data['access_token'],
          instance_url: data['instance_url'] || integration.instance_url,
          oauth_expires_at: 2.hours.from_now
        )
        true
      else
        integration.update!(active: false)
        false
      end
    end

    def refresh_sap_token
      host = integration.instance_url.presence || 'https://my-sap-instance.com'
      token_url = "#{host.chomp('/')}/oauth/token"
      uri = URI(token_url)
      
      req = Net::HTTP::Post.new(uri)
      req.basic_auth(integration.oauth_client_id, integration.oauth_client_secret) if integration.oauth_client_id.present?
      req.set_form_data(
        grant_type: 'refresh_token',
        refresh_token: integration.oauth_refresh_token
      )

      res = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == 'https') do |http|
        http.request(req)
      end

      if res.is_a?(Net::HTTPSuccess)
        data = JSON.parse(res.body)
        integration.update!(
          oauth_access_token: data['access_token'],
          oauth_expires_at: (data['expires_in'] || 3600).seconds.from_now
        )
        true
      else
        integration.update!(active: false)
        false
      end
    end
  end
end
