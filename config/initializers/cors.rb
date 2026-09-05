# config/initializers/cors.rb
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins_list = ENV.fetch("CORS_ORIGINS", "http://localhost:3000,http://localhost:3001").split(",").map(&:strip)
    origins(*origins_list)

    resource "*",
      headers: :any,
      methods: [ :get, :post, :put, :patch, :delete, :options, :head ],
      expose: [ "Authorization", "X-Tenant-ID" ]
  end
end
