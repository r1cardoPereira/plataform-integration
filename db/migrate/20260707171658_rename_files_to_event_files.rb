class RenameFilesToEventFiles < ActiveRecord::Migration[8.1]
  def change
    rename_table :files, :event_files
  end
end
