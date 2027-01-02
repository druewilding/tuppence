# How the owner wants AI apps to talk to them, and their own words for it if they'd rather write some.
class AddAiStyleToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :ai_style, :string, null: false, default: "cheeky"
    add_column :users, :ai_style_words, :text
  end
end
