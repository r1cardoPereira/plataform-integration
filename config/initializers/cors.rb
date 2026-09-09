# config/initializers/cors.rb
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins_list = ENV.fetch("CORS_ORIGINS", "*").split(",").map(&:strip)

    if origins_list.include?("*")
      origins "*"
    else
      origins(*origins_list)
    end

    resource "*",
      headers: :any,
      methods: [ :get, :post, :put, :patch, :delete, :options, :head ],
      expose: [ "Authorization", "X-Tenant-ID" ]
  end
end
