# What the owner fills in to add or change a movement. It turns "45 kr. on coffee" into the ledger's two sides.
class MovementForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  KINDS = %w[spending income transfer].freeze

  attribute :description, :string
  attribute :date, :date
  attribute :account_id, :integer
  attribute :to_account_id, :integer
  attribute :category_id, :integer
  # The category that was chosen when the form was opened, as text. A rule may have sorted the movement since.
  attribute :category_was, :string
  attribute :amount, :string
  attribute :arriving, :string
  attribute :note, :string
  # The note when the form was opened. One may have come from an expected payment since.
  attribute :note_was, :string

  attr_reader :movement
  delegate :kind, :persisted?, :to_param, :to_key, to: :movement

  validates :description, presence: true, unless: -> { transfer? || named_by_bank? }
  validates :date, presence: true
  validate :account_is_chosen, :amount_makes_sense, :note_fits
  validate :category_exists, unless: :transfer?
  with_options if: :transfer? do
    validate :to_account_makes_sense
    validate :arriving_makes_sense
  end

  # So that its fields and address are a movement's.
  def self.model_name = ActiveModel::Name.new(self, nil, "Movement")

  def self.for(movement)
    from, to = (movement.kind == "transfer") ? [movement.leaving, movement.arriving] : movement.money_entries
    category_id = movement.category.id if movement.category && (movement.refund? || !movement.category.uncategorised?)
    new(
      movement:,
      description: (movement.description if movement.bank_name.nil? || movement.named_by_owner?),
      date: movement.date,
      account_id: from.account_id,
      to_account_id: to&.account_id,
      category_id:,
      category_was: category_id.to_s,
      amount: from.money.abs.to_plain_s,
      arriving: (to.money.to_plain_s if to && to.currency != from.currency),
      note: movement.note,
      note_was: movement.note.to_s
    )
  end

  def initialize(attributes = {})
    @movement = attributes.fetch(:movement)
    super(attributes.except(:movement))
  end

  def transfer? = kind == "transfer"

  # Then the description is the owner's own name for it, which it can do without.
  def named_by_bank? = !movement.bank_name.nil?

  # The ones to choose from: those still open, and any that this movement is already in.
  def accounts
    @accounts ||= movement.user.accounts.money.active
      .or(movement.user.accounts.money.where(id: movement.money_entries.map(&:account_id))).order(:name).to_a
  end

  # The ones for this kind of movement. They're the same for every account.
  def categories = @categories ||= movement.user.accounts.categories.where(kind:).order(:name).to_a

  # The accounts that Tuppence can't see, which money can be to or from.
  def unseen_accounts = @unseen_accounts ||= movement.user.accounts.unseen.order(:name).to_a

  # What money in can be a refund for. A refund without a category is different from other money in without one, so the
  # uncategorised one is here too, and comes first.
  def refund_categories
    @refund_categories ||= if kind == "income"
      movement.user.accounts.any_category.where(kind: "spending").order(:name).partition(&:uncategorised?).flatten
    else
      []
    end
  end

  def save
    return false unless valid?

    if movement.record(description: description.presence || movement.bank_name || Movement::DEFAULT_TRANSFER, date:, note: (note unless note_untouched?), keep_category: category_untouched?, **sides)
      CategorySorter.new(movement.user, only: movement).call
      ExpectedPaymentFinder.new(movement.user).call
      movement.reload
      return true
    end

    # What there is to choose from may have changed too.
    @accounts = @categories = @refund_categories = @unseen_accounts = nil
    movement.errors.each { |error| errors.add(attribute_names.include?(error.attribute.to_s) ? error.attribute : :base, error.message) }
    false
  end

  private

  # Whether the owner left the category as it was when they opened the form.
  def category_untouched? = persisted? && !category_was.nil? && category_was == category_id.to_s

  def note_untouched? = persisted? && !note_was.nil? && Movement.normalize_value_for(:note, note.to_s) == Movement.normalize_value_for(:note, note_was)

  def account = accounts.find { |account| account.id == account_id }

  def to_account = accounts.find { |account| account.id == to_account_id }

  def category = [*categories, *refund_categories, *unseen_accounts].find { |category| category.id == category_id }

  # Where the other side of spending or income goes.
  def category_or_none = category || movement.user.ledger_account(kind)

  def money = account && Money.parse(amount, account.currency)

  def sides
    case kind
    when "spending" then {from: account, to: category_or_none, amount: money}
    when "income" then {from: category_or_none, to: account, amount: money}
    when "transfer" then {from: account, to: to_account, amount: money, arriving: money_arriving}
    end
  end

  def exchange? = account && to_account && account.currency != to_account.currency

  def money_arriving = exchange? ? Money.parse(arriving, to_account.currency) : money

  def amount_makes_sense
    check_amount(:amount, money) if account || amount.blank?
  end

  def arriving_makes_sense
    if exchange?
      if arriving.blank?
        errors.add(:arriving, "is needed, because #{to_account.name} is in #{to_account.currency}")
      else
        check_amount(:arriving, money_arriving)
      end
    elsif arriving.present? && account && to_account && Money.parse(arriving, account.currency) != money
      errors.add(:arriving, "should be empty, because both accounts are in #{account.currency}")
    end
  end

  def check_amount(field, money)
    if attributes[field.to_s].blank?
      errors.add(field, "can't be blank")
    elsif money.nil?
      errors.add(field, "doesn't look like an amount. Try something like 1234.50")
    elsif !money.positive?
      errors.add(field, "needs to be more than zero")
    end
  end

  # A transfer may have a longer one, from two payments, which can stay.
  def note_fits
    words = Movement.normalize_value_for(:note, note)
    errors.add(:note, "is too long. Keep it to #{Noted::LONGEST} characters") if words && words.length > Noted::LONGEST && words != movement.note
  end

  def account_is_chosen
    errors.add(:account_id, "needs choosing") unless account
  end

  def category_exists
    errors.add(:category_id, "isn't here any more, so choose another one") if category_id && !category
  end

  def to_account_makes_sense
    if to_account.nil?
      errors.add(:to_account_id, "needs choosing")
    elsif account == to_account
      errors.add(:to_account_id, "needs to be a different account")
    end
  end
end
