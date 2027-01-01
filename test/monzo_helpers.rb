# A pretend Monzo, which answers like the real one. Nothing is sent over the internet. Needs SignInHelpers, for the owner.
module MonzoHelpers
  # What Monzo knows. Tokens only open anything once the owner has approved it in the app.
  class ExampleMonzo
    attr_accessor :payments, :pots, :balance, :approved_at, :expires, :problem
    attr_reader :asked, :access, :refresh

    def initialize(account: "acc_1")
      @account = account
      @payments, @pots, @asked = [], [], []
      @balance = 0
      @tokens = 0
    end

    def answer(request)
      uri = URI(request.path)
      query = URI.decode_www_form(uri.query.to_s).to_h
      @asked << [request.method, uri.path, query]
      return problem if problem
      return token_for(URI.decode_www_form(request.body).to_h) if uri.path == "/oauth2/token"
      return [401, {code: "unauthorized.bad_access_token"}] if request["Authorization"] != "Bearer #{access}"
      return [403, {code: "forbidden.insufficient_permissions"}] unless approved_at

      case uri.path
      when "/accounts" then [200, {accounts: [{id: @account, type: "uk_retail", currency: "GBP", created: 5.years.ago.iso8601, description: "user_1", account_number: "00001234"}, {id: "acc_old", type: "uk_prepaid", closed: true}]}]
      when "/pots" then [200, {pots:}]
      when "/balance" then [200, {balance:, currency: "GBP"}]
      when "/transactions" then page(query)
      when "/oauth2/logout" then [200, {}]
      end
    end

    # As if it were hours later.
    def expire = @access = "expired"

    private

    def token_for(form)
      return [401, {code: "unauthorized.bad_refresh_token"}] if form["grant_type"] == "refresh_token" && form["refresh_token"] != refresh

      @tokens += 1
      @access, @refresh = "access-#{@tokens}", "refresh-#{@tokens}"
      [200, {access_token: access, refresh_token: refresh, expires_in: 21600}]
    end

    def page(query)
      since = query["since"]
      index = payments.index { |payment| payment[:id] == since }
      from = Time.iso8601(index ? payments[index][:created] : since)
      before = query["before"] ? Time.iso8601(query["before"]) : Time.current + 1.second
      return [400, {code: "bad_request.invalid_time_range"}] if before - from > 365.days
      return [403, {code: "forbidden"}] if approved_at < 5.minutes.ago && from < 90.days.ago

      # Both ends are left out.
      rest = index ? payments.drop(index + 1) : payments.select { |payment| Time.iso8601(payment[:created]) > from }
      rest = rest.select { |payment| Time.iso8601(payment[:created]) < before }
      [200, {transactions: rest.first(query["limit"].to_i)}]
    end
  end

  def with_monzo(monzo = ExampleMonzo.new, **changes)
    settings = Rails.configuration.x.tuppence
    Rails.configuration.x.tuppence = ActiveSupport::OrderedOptions.new.merge!(settings.to_h)
      .merge!(monzo_client_id: "example-client", monzo_client_secret: "example-secret").merge!(changes)
    BankSource.monzo = Class.new(Monzo) do
      define_method(:ask) do |_address, request, _patience|
        status, answer = monzo.answer(request)
        [Net::HTTPResponse::CODE_TO_OBJ.fetch(status.to_s).new("1.1", status.to_s, ""), JSON.parse(answer.to_json)]
      end
    end
    yield monzo
  ensure
    BankSource.monzo = nil
    Rails.configuration.x.tuppence = settings
  end

  # In pence, and negative if it left.
  def monzo_payment(amount, name = "Example Shop", at: Time.current, settled: true, **details)
    @monzo_payments = @monzo_payments.to_i + 1
    at = at.utc.iso8601(3)
    {id: "tx_#{@monzo_payments}", created: at, settled: settled ? at : "", amount:, currency: "GBP", description: "EXAMPLE SHOP LEEDS GBR", notes: "", scheme: "mastercard",
     merchant: {name:}, metadata: {mcc: "5411"}, **details}
  end

  def pot_payment(amount, pot: "pot_1", **details)
    monzo_payment(amount, merchant: nil, description: pot, scheme: "uk_retail_pot", metadata: {pot_id: pot}, **details)
  end

  # Signed in and approved, with a bank account for the current account and each pot.
  def connect_monzo(monzo)
    connection = BankConnection.start(user: owner, bank_name: "Monzo", country: "GB")
    connection.sign_in("code")
    monzo.approved_at = Time.current
    connection.finish
    connection
  end
end
