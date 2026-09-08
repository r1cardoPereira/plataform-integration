class UpdateUserRolesForMasterAdmin < ActiveRecord::Migration[8.0]
  def up
    # Atualiza usuários que eram master_admin (valor 1) para o novo valor 2,
    # liberando o valor 1 para admin_customer.
    execute "UPDATE users SET role = 2 WHERE role = 1;"
  end

  def down
    execute "UPDATE users SET role = 1 WHERE role = 2;"
  end
end
