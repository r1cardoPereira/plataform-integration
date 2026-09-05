# frozen_string_literal: true

module Api
  module V1
    class HealthController < ActionController::API
      # GET /api/v1/up
      # GET /api/v1/health
      # GET /api/v1/ping
      def show
        render json: { status: "ok", message: "pong" }, status: :ok
      end
    end
  end
end
