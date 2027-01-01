# Whether a rule for money out also sorts money that comes back, and whether its words have to be whole ones. Rules that are
# already there stay as they were, so nothing moves until the owner says so.
class LetRulesSortMoneyInToo < ActiveRecord::Migration[8.1]
  def change
    add_column :category_rules, :money_in_too, :boolean, null: false, default: false
    add_column :category_rules, :whole_words, :boolean, null: false, default: false
  end
end
