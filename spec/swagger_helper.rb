# frozen_string_literal: true

require 'rails_helper'

# spec/swagger_helper.rb
RSpec.configure do |config|
  config.openapi_root = Rails.root.to_s + '/swagger'

  config.openapi_specs = {
    'v1/swagger.yaml' => {
      openapi: '3.0.1',
      info: {
        title: 'Event Integration Platform API',
        version: 'v1',
        description: 'Documentação dos endpoints da plataforma de orquestração de eventos.'
      },
      paths: {},
      # --- CONFIGURAÇÃO DE SEGURANÇA PARA O SUCESSO DA PLATAFORMA ---
      components: {
        securitySchemes: {
          # Autenticação do Portal Administrativo (Devise + JWT)
          UserJwtAuth: {
            type: :http,
            scheme: :bearer,
            bearerFormat: 'JWT',
            description: 'Insira o token JWT recebido no login do Portal Admin.'
          },
          # Autenticação dos Aplicativos Externos (Endpoint de Eventos)
          ProjectApiKey: {
            type: :apiKey,
            in: :header,
            name: 'X-API-KEY',
            description: 'Chave de API única gerada por projeto.'
          }
        }
      }
    }
  }

  config.openapi_format = :yaml
end
