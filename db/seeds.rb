# db/seeds.rb

if Rails.env.development? || ENV["ALLOW_DEMO_SEED"] == "true"
  demo_password = ENV.fetch("DEMO_SEED_PASSWORD", "password123")
  api_base = ENV.fetch("API_BASE_URL", "http://localhost:3000").chomp("/")

  # 1. Provisiona os Clientes (Tenants)
  master_customer = Customer.find_or_create_by!(slug: "master-org") do |c|
    c.name = "Hub Admin (Master)"
  end

  xpto_customer = Customer.find_or_create_by!(slug: "xpto-logistics") do |c|
    c.name = "XPTO Logistics S.A."
  end

  acme_customer = Customer.find_or_create_by!(slug: "acme-engineering") do |c|
    c.name = "Acme Engineering"
  end

  # 2. Provisiona os Usuários Associados
  User.find_or_create_by!(email: "admin@hub.com") do |u|
    u.password = demo_password
    u.password_confirmation = demo_password
    u.customer = master_customer
    u.role = :master_admin
  end

  User.find_or_create_by!(email: "carlos@xpto.com") do |u|
    u.password = demo_password
    u.password_confirmation = demo_password
    u.customer = xpto_customer
    u.role = :regular
  end

  User.find_or_create_by!(email: "dev@hub.dev") do |u|
    u.password = demo_password
    u.password_confirmation = demo_password
    u.customer = acme_customer
    u.role = :admin_customer
  end

  # 3. Projeto Demo com Conectores, Mapeamentos e Histórico para Onboarding
  demo_project = Project.find_or_create_by!(customer: acme_customer, name: "E-commerce Events Hub")

  webhook_int = Integration.find_or_create_by!(project: demo_project, name: "Mock Webhook Receiver") do |i|
    i.system_type = "webhook"
    i.active = true
    i.credentials = {
      "url" => "#{api_base}/api/v1/mock_receiver/orders",
      "http_method" => "POST",
      "signing_secret" => ENV.fetch("DEMO_WEBHOOK_SECRET", "demo_hmac_secret")
    }
  end

  supabase_int = Integration.find_or_create_by!(project: demo_project, name: "Supabase Orders DB") do |i|
    i.system_type = "supabase"
    i.active = true
    i.credentials = {
      "project_url" => "https://demo-project.supabase.co",
      "api_key" => "demo_supabase_service_key",
      "table" => "order_events",
      "write_mode" => "upsert",
      "on_conflict" => "external_id",
      "schema" => "public"
    }
  end

  slack_int = Integration.find_or_create_by!(project: demo_project, name: "Slack #ops-orders") do |i|
    i.system_type = "slack"
    i.active = true
    i.credentials = {
      "webhook_url" => "#{api_base}/api/v1/mock_receiver/slack",
      "channel_label" => "#ops-orders",
      "title_prefix" => "Pedido Pago"
    }
  end

  Mapping.find_or_create_by!(
    integration: webhook_int,
    name: "Pedido Pago -> Webhook",
    event_type: "order.paid"
  ) do |m|
    m.rules = {
      "target_object" => "orders_webhook",
      "fields" => [
        { "source" => "data.id", "target" => "order_id" },
        { "source" => "data.customer.email", "target" => "customer_email", "transform" => "LOWERCASE" },
        { "source" => "data.amount", "target" => "total_cents" }
      ]
    }
  end

  Mapping.find_or_create_by!(
    integration: supabase_int,
    name: "Pedido Pago -> Supabase order_events",
    event_type: "order.paid"
  ) do |m|
    m.rules = {
      "target_object" => "order_events",
      "fields" => [
        { "source" => "data.id", "target" => "external_id" },
        { "source" => "data.status", "target" => "status", "transform" => "UPPERCASE" },
        { "source" => "data.amount", "target" => "amount" }
      ]
    }
  end

  Mapping.find_or_create_by!(
    integration: slack_int,
    name: "Pedido Pago -> Slack #ops-orders",
    event_type: "order.paid"
  ) do |m|
    m.rules = {
      "target_object" => "#ops-orders",
      "fields" => [
        { "source" => "data.id", "target" => "pedido" },
        { "source" => "data.amount", "target" => "valor" }
      ]
    }
  end

  sample_events = [
    { external_id: "demo_evt_001", event_type: "order.paid", status: "SUCCESS", message: "Pipeline concluído. 3 mapeamento(s) entregue(s) com sucesso.", job_status: "success" },
    { external_id: "demo_evt_002", event_type: "order.paid", status: "SUCCESS", message: "Pipeline concluído. 3 mapeamento(s) entregue(s) com sucesso.", job_status: "success" },
    { external_id: "demo_evt_003", event_type: "order.paid", status: "FAILED",  message: "Falha no despacho de 1 mapeamento(s): Supabase timeout", job_status: "failed" },
    { external_id: "demo_evt_004", event_type: "order.paid", status: "SUCCESS", message: "Pipeline concluído. 3 mapeamento(s) entregue(s) com sucesso.", job_status: "success" }
  ]

  sample_events.each_with_index do |spec, idx|
    event = Event.find_or_create_by!(project: demo_project, external_id: spec[:external_id]) do |e|
      e.event_type = spec[:event_type]
      e.status = spec[:status]
      e.payload = {
        data: {
          id: "ORD-2026-00#{idx + 1}",
          status: "paid",
          amount: (19900 + idx * 4500),
          customer: { email: "cliente#{idx + 1}@acme.dev" }
        }
      }
    end

    if event.jobs.empty?
      event.jobs.create!(status: spec[:job_status], error_message: spec[:message])
    end

    unless AuditLog.exists?(event: event)
      AuditLog.create!(
        customer: acme_customer,
        event: event,
        action: "event_processed",
        details: { status: spec[:status], message: spec[:message] }
      )
    end
  end

  puts "Banco de dados semeado com sucesso!"
  puts "Demo Admin (Acme Engineering): dev@hub.dev (Project API Key: #{demo_project.api_key})"
  puts "Master Admin: admin@hub.com"
  puts "Usuário Regular: carlos@xpto.com"
else
  puts "Ignorando seeds em ambiente de não-desenvolvimento (#{Rails.env})."
end
