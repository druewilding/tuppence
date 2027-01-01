# What the owner said about one kind of payment that leaves one of their accounts and arrives in another, such as "To
# Lunch money" arriving as "From Everyday". If it's accepted, each pair becomes a transfer, now and after every fetch.
# If it isn't, they stay as money out and money in, and Tuppence doesn't ask again.
class TransferRule < ApplicationRecord
  belongs_to :user
  belongs_to :from_account, class_name: "Account"
  belongs_to :to_account, class_name: "Account"
  # When an AI app gave this answer, unless the owner has changed it since.
  belongs_to :transfer_change, optional: true
  # The transfers it has made.
  has_many :movements, dependent: :nullify

  scope :accepted, -> { where(accepted: true) }

  validates :leaving_words, :arriving_words, presence: true
  validate :accounts_are_the_owners
  before_update { self.transfer_change = nil if accepted_changed? }

  def key = [from_account_id, to_account_id, leaving_words, arriving_words]

  # Forgets the answer, and turns its transfers back into money out and money in. Returns false, and changes nothing, if
  # one of them can't be.
  def undo
    # By itself, so that it all goes back even when it's part of undoing several.
    transaction(requires_new: true) do
      movements.to_a.each do |movement|
        next if movement.split(sort: false)

        errors.add(:base, movement.errors[:base].first)
        raise ActiveRecord::Rollback
      end
      CategorySorter.new(user).call
      destroy!
    end.present?
  end

  private

  def accounts_are_the_owners
    errors.add(:base, "Those accounts belong to someone else") if [from_account, to_account].compact.any? { |account| account.user_id != user_id || !account.money? }
    errors.add(:base, "Those are the same account") if from_account_id == to_account_id
  end
end
