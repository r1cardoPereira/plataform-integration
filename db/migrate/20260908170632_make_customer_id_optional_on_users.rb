class MakeCustomerIdOptionalOnUsers < ActiveRecord::Migration[8.1]
  def up
    # Remove a constraint NOT NULL e a foreign key existente
    remove_foreign_key :users, :customers
    change_column_null :users, :customer_id, true

    # Recria a FK como opcional (deferrable para não bloquear saves parciais)
    add_foreign_key :users, :customers, on_delete: :restrict, validate: false
  end

  def down
    remove_foreign_key :users, :customers
    change_column_null :users, :customer_id, false
    add_foreign_key :users, :customers
  end
end
