# db/seeds.rb

if Rails.env.development?
  # 1. Provisiona os Clientes (Tenants)
  master_customer = Customer.find_or_create_by!(slug: 'master-org') do |c|
    c.name = 'Hub Admin (Master)'
  end

  xpto_customer = Customer.find_or_create_by!(slug: 'xpto-logistics') do |c|
    c.name = 'XPTO Logistics S.A.'
  end

  # 2. Provisiona os Usuários Associados
  # Master Admin
  User.find_or_create_by!(email: 'admin@hub.com') do |u|
    u.password = 'password123'
    u.password_confirmation = 'password123'
    u.customer = master_customer
    u.role = :master_admin
  end

  # Usuário Regular
  User.find_or_create_by!(email: 'carlos@xpto.com') do |u|
    u.password = 'password123'
    u.password_confirmation = 'password123'
    u.customer = xpto_customer
    u.role = :regular
  end

  puts "🌱 Banco de dados semeado com sucesso!"
  puts "🔑 Master Admin: admin@hub.com | password123"
  puts "🔑 Usuário Regular: carlos@xpto.com | password123"
else
  puts "⚠️ Ignorando seeds em ambiente de não-desenvolvimento (#{Rails.env})."
end
