class CreateProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects, id: :uuid do |t|
      t.references :customer, null: false, foreign_key: true, type: :uuid
      t.string :name

      t.timestamps
    end
  end
end
