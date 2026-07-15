# config/initializers/cors.rb
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    # Origens permitidas via ENV para suportar dev/staging/prod sem alterar código.
    # Exemplo: CORS_ORIGINS="https://app.empresa.com,https://staging.empresa.com"
    origins_list = ENV.fetch("CORS_ORIGINS", "http://localhost:3001").split(",").map(&:strip)
    origins(*origins_list)

    resource "*",
      headers: :any,
      methods: [ :get, :post, :put, :patch, :delete, :options, :head ],
      expose: [ "Authorization" ]
  end
end
