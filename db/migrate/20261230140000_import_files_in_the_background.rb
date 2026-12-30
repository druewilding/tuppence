class ImportFilesInTheBackground < ActiveRecord::Migration[8.1]
  def change
    add_column :file_imports, :importing_since, :datetime
    add_column :file_imports, :import_token, :string
    add_column :file_imports, :problem, :string
  end
end
