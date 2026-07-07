#!/usr/bin/env rails runner

require 'net/http'
require 'uri'
require 'json'

# --- 1. SETUP DE DADOS NO BANCO DE DADOS (Seeding E2E) ---
puts "=== [E2E] Inicializando cenário de teste no banco de dados ==="

customer = Customer.find_or_create_by!(slug: 'e2e-customer') do |c|
  c.name = 'Cliente de Teste E2E'
end

project = Project.find_or_initialize_by(name: 'Projeto de Teste E2E')
project.customer = customer
project.api_key = 'e2e_test_api_key_12345'
project.save!

puts "✅ Projeto configurado com X-API-KEY: #{project.api_key}"

# Configura integração com endpoint mock (httpbin.org/post) que retorna HTTP 200 de sucesso
integration = Integration.find_or_initialize_by(
  project: project,
  system_type: 'salesforce',
  name: 'Salesforce E2E Test'
)
integration.encrypted_credentials = {
  url: 'https://httpbin.org/post',
  token: 'mock_salesforce_token_e2e'
}
integration.active = true
integration.save!

puts "✅ Integração criada com credenciais criptografadas (URL: #{integration.encrypted_credentials[:url]})"

# Define regras de transformação sem código para o teste
mapping = Mapping.find_or_initialize_by(
  integration: integration,
  event_type: 'delivery_completed'
)
mapping.name = 'Mapeamento Contatos E2E'
mapping.rules = {
  target_object: 'Contact',
  fields: [
    { source: 'driver.name', target: 'FullName', transform: 'UPPERCASE' },
    { source: 'order_id', target: 'ExternalID', transform: 'NONE' }
  ]
}
mapping.save!

puts "✅ Mapeamento criado com regras de transformação: driver.name -> FullName (UPPERCASE)"

# --- 2. DISPARO HTTP DO EVENTO (Simulando o Cliente Ingerindo Dados) ---
external_id = "evt_e2e_#{Time.now.to_i}"
payload_data = {
  event: {
    external_id: external_id,
    event_type: 'delivery_completed',
    payload: {
      order_id: 'ORDER-E2E-999',
      driver: { name: 'ricardo pereira' }
    }
  }
}

puts "\n=== [E2E] Ingerindo novo evento via API REST ==="
puts "POST http://localhost:3000/api/v1/events"
puts "Headers: { 'X-API-KEY': '#{project.api_key}', 'Content-Type': 'application/json' }"
puts "Payload: #{payload_data.to_json}"

uri = URI.parse("http://localhost:3000/api/v1/events")
http = Net::HTTP.new(uri.host, uri.port)
request = Net::HTTP::Post.new(uri.path)
request["X-API-KEY"] = project.api_key
request["Content-Type"] = "application/json"
request.body = payload_data.to_json

begin
  response = http.request(request)
  puts "Status Retornado pela API: #{response.code} #{response.message}"
  puts "Corpo da Resposta: #{response.body}"

  if response.code.to_i != 202
    puts "❌ ERRO: A API de ingestão falhou. Certifique-se de que o servidor Rails (docker-compose) esteja rodando na porta 3000."
    exit 1
  end
rescue StandardError => e
  puts "❌ ERRO ao conectar na API: #{e.message}"
  puts "Dica: Você precisa subir o ambiente de desenvolvimento usando 'docker compose up' antes de rodar este script!"
  exit 1
end

# --- 3. AGUARDANDO E POLLING DO PROCESSAMENTO ASSÍNCRONO ---
puts "\n=== [E2E] Aguardando processamento assíncrono (Solid Queue) ==="
event = nil
10.times do |i|
  print "."
  sleep 1.5
  event = Event.find_by(external_id: external_id)
  break if event && event.status != 'PENDING'
end
puts "\n"

if event.nil?
  puts "❌ ERRO: Evento não foi salvo no banco de dados."
  exit 1
end

# --- 4. EXIBIÇÃO DE RESULTADOS DA AUDITORIA E JOBS ---
puts "\n=== [E2E] Resultado do Processamento no Banco de Dados ==="
puts "ID do Evento: #{event.id}"
puts "Status Final do Evento: #{event.status}"

jobs = event.jobs.order(created_at: :desc)
puts "\nHistórico de Jobs Cadastrados (#{jobs.count}):"
jobs.each do |job|
  puts "  - ID: #{job.id} | Status: #{job.status.upcase} | Erro/Resposta: #{job.error_message}"
end

audit_logs = AuditLog.where(event_id: event.id)
puts "\nLogs de Auditoria Gravados (#{audit_logs.count}):"
audit_logs.each do |log|
  puts "  - Ação: #{log.action} | Cliente: #{log.customer.name}"
  puts "    Detalhes: #{log.details}"
end

if event.status == 'SUCCESS'
  puts "\n🎉 SUCESSO! O pipeline rodou ponta a ponta: Ingestão -> Transformação -> Envio HTTP -> Auditoria."
else
  puts "\n❌ FALHA: O evento não foi concluído com sucesso. Verifique os logs dos containers."
  exit 1
end
