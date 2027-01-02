# The owner of this copy of Tuppence. There's only ever one, but everything belongs to a user all the same.
class User < ApplicationRecord
  # The most they can tell AI apps about themselves, in characters, as it goes with every answer.
  MOST_ABOUT = 2000

  has_many :passkeys, dependent: :destroy
  has_many :sessions, dependent: :destroy
  has_many :sent_forms, dependent: :delete_all
  has_many :connected_apps, dependent: :destroy
  has_many :expected_payments, dependent: :delete_all
  # In this order, as an account can't go while money has moved through it.
  has_many :movements, dependent: :destroy
  has_many :transfer_rules, dependent: :destroy
  has_many :category_rules, dependent: :destroy
  has_many :rule_changes, dependent: :destroy
  has_many :sorting_changes, dependent: :delete_all
  has_many :transfer_changes, dependent: :delete_all
  has_many :name_changes, dependent: :delete_all
  has_many :note_changes, dependent: :delete_all
  has_many :about_changes, dependent: :delete_all
  has_many :plans, dependent: :destroy
  has_many :buckets, dependent: :destroy
  has_many :bucket_changes, dependent: :delete_all
  has_many :accounts, dependent: :destroy
  has_many :bank_connections, dependent: :destroy
  has_many :file_imports, dependent: :destroy

  after_create :add_basic_categories
  # Turning AI features off cuts every app off. Turning them on does too, in case one was being let in at the same moment.
  before_update -> { connected_apps.destroy_all }, if: :will_save_change_to_ai_features?

  # Browsers send two characters for the end of a line.
  normalizes :ai_style_words, :about_owner, with: ->(words) { words.gsub("\r\n", "\n").strip.presence }

  validates :main_currency, inclusion: {in: Money::DECIMAL_PLACES.keys}, allow_nil: true
  validates :ai_style, inclusion: {in: AiStyle::ALL}
  validates :ai_style_words, presence: {message: "Write how you'd like your app to talk, or choose another style"}, if: -> { ai_style == AiStyle::OWN }
  validates :ai_style_words, length: {maximum: AiStyle::MOST_WORDS, message: "Keep this to #{AiStyle::MOST_WORDS} characters"}
  validates :about_owner, length: {maximum: MOST_ABOUT, message: "Keep this to #{MOST_ABOUT} characters"}

  class AlreadyClaimed < StandardError; end
  class WrongCode < StandardError; end

  # Makes the owner and their first passkey, using up the setup code. All of it happens, or none of it does.
  # SQLite lets one transaction write at a time, so two people can't both get here first.
  def self.claim!(code:, passkey_handle:, passkey:)
    transaction do
      raise AlreadyClaimed if exists?
      raise WrongCode unless OneTimeCode.redeem(:setup, code)

      create!(passkey_handle:).tap { |user| user.passkeys.create!(passkey) }
    end
  end

  # The ledger's side of things, such as where spending goes. Made the first time it's needed.
  def ledger_account(kind)
    accounts.find_or_create_by!(kind:, name: Account::LEDGER_KINDS.fetch(kind))
  end

  # Every currency they have an account in, with the main one first.
  def currencies = accounts.money.distinct.pluck(:currency).sort_by { |currency| currency_order(currency) }

  # For sorting by: the main currency comes first, if they've chosen one, and the others are in alphabetical order.
  def currency_order(currency) = [(currency == main_currency) ? 0 : 1, currency]

  # What AI apps are told about how to talk to them.
  def ai_style_guide = AiStyle.guide(ai_style, ai_style_words)

  # The plan they're using now, if there is one.
  def current_plan = plans.current.newest_first.first

  # The last plan, once it's time for the one after: from its payday until there's another.
  def plan_to_follow
    plan = current_plan
    return plans.order(ends_on: :desc).newest_first.first unless plan

    plan if plan.last_day?
  end

  # What's in all their open accounts, with one amount for each currency.
  def balances
    Account.balances(accounts.money.active.to_a).values.group_by(&:currency).sort_by { |currency, _| currency_order(currency) }.map { |_, amounts| amounts.sum(Money.new(minor_units: 0, currency: amounts.first.currency)) }
  end

  private

  def add_basic_categories
    Account::BASIC_CATEGORIES.each do |kind, names|
      # First, so that the owner can't take its name.
      ledger_account(kind)
      names.each { |name, emoji| accounts.create!(kind:, name:, emoji:) }
    end
  end
end
