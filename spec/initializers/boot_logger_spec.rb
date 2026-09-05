# spec/initializers/boot_logger_spec.rb
require "rails_helper"

RSpec.describe "Boot Logging Configuration" do
  it "tem a sincronização do stdout habilitada para log imediato" do
    # Garante que as mensagens de log não fiquem presas em buffer no Docker
    expect($stdout.sync).to be(true)
  end
end

