# A bank that says whatever the test wants. Nothing is sent over the internet. Needs SignInHelpers, for the owner.
module BankHelpers
  class ExampleBank < PretendBank
    attr_accessor :payments, :balance, :balance_details, :accounts, :error
    attr_reader :asked

    def initialize
      @payments = []
      @balance = "0"
      @balance_details = {"balance_type" => "ITBD"}
      @accounts = [ExampleBank.account]
      @asked = []
    end

    def self.account(hash = "example", uid: "uid-1", currency: "DKK", **details)
      {"uid" => uid, "identification_hash" => hash, "currency" => currency, "details" => "Everyday account",
       "cash_account_type" => "CACC", "account_id" => {"iban" => "DK0000000000001234"}, **details.stringify_keys}
    end

    def approve(code) = answer(:approve, code) { {"session_id" => "session-#{asked.size}", "accounts" => accounts} }

    def close(session_id) = answer(:close, session_id) { {} }

    def balances(uid, browser: {})
      return [] unless balance

      [{"balance_amount" => {"currency" => "DKK", "amount" => balance}, **balance_details}]
    end

    # Newest first, like most banks.
    def transactions(uid, from: nil, browser: {})
      answer(:transactions, uid, from, browser) do
        payments.select { |payment| from.nil? || payment["booking_date"].nil? || Date.parse(payment["booking_date"]) >= from }.reverse
      end
    end

    private

    def answer(*asked)
      @asked << asked
      raise BankSource::Error, error if error

      yield
    end
  end

  def bank_payment(amount, name = "Example Shop", on: Date.current, reference: nil, **details)
    arriving = !amount.start_with?("-")
    {"transaction_amount" => {"currency" => "DKK", "amount" => amount.delete("-")}, "credit_debit_indicator" => arriving ? "CRDT" : "DBIT",
     "status" => "BOOK", "booking_date" => on.iso8601, "entry_reference" => reference,
     (arriving ? "debtor" : "creditor") => {"name" => name}, **details.stringify_keys}
  end

  def with_bank(bank = ExampleBank.new)
    BankSource.pretend = bank
    yield bank
  ensure
    BankSource.pretend = nil
  end

  # Approved at the bank, with a bank account for each of the bank's accounts.
  def connect_bank(bank)
    connection = owner.bank_connections.create!(bank_name: "Example Bank", country: "DK", valid_until: 90.days.from_now, state_digest: SecureRandom.hex)
    connection.approve("code", source: bank)
    connection
  end

  def with_enable_banking(**changes)
    settings = Rails.configuration.x.tuppence
    key = [OpenSSL::PKey::RSA.new(2048).to_pem].pack("m0")
    Rails.configuration.x.tuppence = ActiveSupport::OrderedOptions.new.merge!(settings.to_h)
      .merge!(enable_banking_app_id: "example-app", enable_banking_key: key).merge!(changes)
    yield
  ensure
    Rails.configuration.x.tuppence = settings
  end
end
