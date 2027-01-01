# The migration before this one used to take the rule away from every transfer that had been joined up, so they couldn't be undone. What the banks
# said about both ends is still there, which is how the rule was found in the first place. It does nothing if none are missing.
class GiveTransfersTheirRulesBack < ActiveRecord::Migration[8.1]
  def up
    say_with_time("Looking for transfers without their rule") do
      User.find_each.sum { |user| give_back(user) }
    end
  end

  def down
  end

  private

  def give_back(user)
    rules = user.transfer_rules.accepted.index_by(&:key)
    user.movements.where(kind: "transfer", transfer_rule_id: nil).includes(:bank_transactions, entries: :account).find_each.count do |movement|
      rule = rules[key(movement)]
      rule&.then { movement.update_columns(transfer_rule_id: it.id) }
    end
  end

  # Nil for one that was added by hand, or whose amounts or accounts the owner has changed since, as those never have a rule.
  def key(movement)
    ends = [movement.leaving, movement.arriving]
    rows = ends.map do |entry|
      movement.bank_transactions.find { |row| row.description_before && row.account_id == entry&.account_id && row.minor_units == entry.minor_units }
    end
    [*rows.map(&:account_id), *rows.map { |row| row.payment.kind_of_words }] if rows.all?
  end
end
