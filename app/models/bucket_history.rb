# Everything that has gone in and out of a bucket, newest first.
class BucketHistory
  # `movement` is the payment, if it was one.
  Item = Data.define(:date, :name, :account, :money, :movement)

  def initialize(bucket)
    @bucket = bucket
  end

  def items = @items ||= [*put_in, *paid].sort_by { |item| [item.date, item.movement ? 1 : 0] }.reverse

  private

  def put_in = @bucket.entries.includes(:account).order(:id).map { |entry| Item.new(date: entry.made_on, name: entry.name, account: entry.account, money: entry.money, movement: nil) }

  def paid
    @bucket.movements.includes(entries: :account).order(:date, :id).flat_map do |movement|
      movement.money_entries.map { |entry| Item.new(date: movement.date, name: movement.description, account: entry.account, money: entry.money, movement:) }
    end
  end
end
