# spec/initializers/omniauth_full_host_spec.rb
require "rails_helper"

RSpec.describe "OmniAuth.config.full_host" do
  around do |example|
    prev_api_url = ENV["API_URL"]
    example.run
  ensure
    ENV["API_URL"] = prev_api_url
  end

  it "deriva host e protocolo HTTPS a partir dos headers de proxy reverso quando API_URL está ausente" do
    ENV.delete("API_URL")
    env = Rack::MockRequest.env_for(
      "http://web:3000/api/v1/auth/google_oauth2",
      "HTTP_HOST" => "web:3000",
      "HTTP_X_FORWARDED_HOST" => "api.example.com",
      "HTTP_X_FORWARDED_PROTO" => "https"
    )

    expect(OmniAuth.config.full_host.call(env)).to eq("https://api.example.com")
  end

  it "extrai o primeiro protocolo em cadeias multi-hop X-Forwarded-Proto" do
    ENV.delete("API_URL")
    env = Rack::MockRequest.env_for(
      "http://web:3000/api/v1/auth/github",
      "HTTP_X_FORWARDED_HOST" => "api.example.com, internal.proxy",
      "HTTP_X_FORWARDED_PROTO" => "https, http"
    )

    expect(OmniAuth.config.full_host.call(env)).to eq("https://api.example.com")
  end

  it "prioriza ENV['API_URL'] removendo barra final quando configurado" do
    ENV["API_URL"] = "https://custom-api.example.com/"
    env = Rack::MockRequest.env_for("http://web:3000/api/v1/auth/google_oauth2")

    expect(OmniAuth.config.full_host.call(env)).to eq("https://custom-api.example.com")
  end
end
