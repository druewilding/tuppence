# Payments used to be called whatever the bank said, even if that was only an account number. The bank's own words are
# still kept with each one.
class RenamePaymentsWithOnlyANumber < ActiveRecord::Migration[8.1]
  def up
    BankTransaction.where.not(movement_id: nil).includes(:account, :movement).find_each do |row|
      # Anything else is a name that the owner chose.
      next unless row.movement.description == row.payment.words

      description = row.payment.description
      row.movement.update_columns(description:) if description != row.movement.description
    end
  end

  def down
  end
end
