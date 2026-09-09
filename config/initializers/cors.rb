# config/initializers/cors.rb
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    allowed_origins = [
      /\Ahttps:\/\/[a-zA-Z0-9-]+\.vercel\.app\z/,
      /\Ahttps?:\/\/localhost(:\d+)?\z/,
      /\Ahttps?:\/\/127\.0\.0\.1(:\d+)?\z/
    ]

    if ENV["CORS_ORIGINS"].present?
      ENV["CORS_ORIGINS"].split(",").each do |origin|
        cleaned = origin.strip
        allowed_origins << cleaned unless cleaned.empty?
      end
    end

    origins(*allowed_origins)

    resource "*",
      headers: :any,
      methods: [ :get, :post, :put, :patch, :delete, :options, :head ],
      expose: [ "Authorization", "X-Tenant-ID" ]
  end
end
