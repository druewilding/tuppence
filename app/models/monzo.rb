# Reads the owner's Monzo account and its pots, through Monzo's own API: https://docs.monzo.com. docs/BANKS.md explains how
# to set it up. It's a BankSource for one connection, whose tokens it uses and renews.
#
# Monzo's tokens could also move money in and out of pots, so this only ever asks to read. Never add anything else.
class Monzo
  include AsksBanks

  NAME = "Monzo"
  COUNTRY = "GB"
  ADDRESS = "https://api.monzo.com"
  SIGN_IN_ADDRESS = "https://auth.monzo.com/"
  # How long the owner's approval lasts.
  LASTS = 90.days
  # For a few minutes after that, there's the full history. Then it's the last 90 days, and a little less to be safe.
  FULL_HISTORY = 5.minutes
  SHORT_HISTORY = 88.days
  # Some payments never settle, though Monzo has taken them off for good. After this long they count as settled: longer than
  # a hotel takes, and while a fetch without the full history can still see them.
  SETTLED_AFTER = 60.days
  # How much of the older history to ask for at once.
  PIECE = 180
  # Before Monzo had any customers.
  BEGINNING = Date.new(2015, 1, 1)
  # Payments have the day they happened in the UK, as in Monzo's app, wherever the owner is.
  ZONE = ActiveSupport::TimeZone["Europe/London"]

  PER_PAGE = 100
  MOST_PAGES = 1000
  # In seconds, as for EnableBanking.
  PAGE_LIMIT = 20

  POT = /\Apot_\w+\z/
  CASH_MACHINE = "6011"

  class << self
    def unused? = settings.values.all?(&:blank?)

    # What's wrong with the settings, without repeating them.
    def problem
      missing = settings.select { |_, value| value.blank? }.keys
      "This setting is missing: #{missing.map { |name| "TUPPENCE_#{name.upcase}" }.to_sentence}." if missing.any?
    end

    # Where Monzo sends the owner back to. Monzo has to know it, exactly.
    def return_address = "#{Rails.configuration.x.root_url}/monzo/approved"

    def settings = Rails.configuration.x.tuppence.to_h.slice(:monzo_client_id, :monzo_client_secret)
  end

  def initialize(connection = nil, address: ADDRESS, time_limit: 5.minutes, page_limit: PAGE_LIMIT)
    @connection = connection
    @address = URI(address)
    @time_limit = time_limit
    @page_ends_at = now + page_limit
    @found, @reached, @stopped_by, @complete_from = {}, {}, {}, {}
    # Worked out once, so that a payment can't be waiting in the list and settled in the balance.
    @settled_before = SETTLED_AFTER.ago
  end

  def banks(_country) = [{"name" => NAME, "maximum_consent_validity" => LASTS.to_i}]

  # Gives the address where the owner signs in.
  def start(state:, **)
    "#{SIGN_IN_ADDRESS}?#{{client_id: setting(:monzo_client_id), redirect_uri: self.class.return_address, response_type: "code", state:}.to_query}"
  end

  # Gets the first tokens. They don't open anything until the owner approves it in Monzo's app too.
  def sign_in(code)
    response, answer = ask_for_tokens(grant_type: "authorization_code", redirect_uri: self.class.return_address, code:)
    raise BankSource::Error, problem_with(response, answer, otherwise: "EXPIRED_AUTHORIZATION_CODE") unless response.is_a?(Net::HTTPSuccess)

    keep(answer)
  end

  # Every account and pot, as EnableBanking describes them. Raises MONZO_NOT_APPROVED until the owner has approved it.
  def accounts
    current = get("/accounts").fetch("accounts").reject { |account| account["closed"] }
      .select { |account| account["type"].blank? || account["type"].start_with?("uk_retail") }
    raise BankSource::Error, "MONZO_NOT_APPROVED" if current.empty?

    current.flat_map do |account|
      pots = pots_in(account["id"]).reject { |pot| pot["deleted"] }
      [describe_account(account), *pots.map { |pot| describe_pot(pot, account) }]
    end
  end

  # Ends Tuppence's access.
  def close(_session_id)
    response, answer = ask_with_token(Net::HTTP::Post, "/oauth2/logout", patience("/oauth2/logout"))
    raise BankSource::Error, problem_with(response, answer) unless response.is_a?(Net::HTTPSuccess)
  end

  # What's in it without payments that haven't settled, which Monzo has already taken off.
  def balances(uid, browser: {})
    account, pot = uid.split(":")
    if pot
      details = pots_in(account).find { |some| some["id"] == pot && !some["deleted"] }
      return [] unless details

      minor_units, currency = details.values_at("balance", "currency")
    else
      minor_units, currency = get("/balance", account_id: account).values_at("balance", "currency")
      waiting = (@found[account] || find(account, SHORT_HISTORY.ago.to_date)).reject { |payment| declined?(payment) || settled?(payment) }
      minor_units -= waiting.sum { |payment| payment["amount"] }
    end
    [{"balance_type" => "ITBD", "balance_amount" => amount(minor_units, currency)}]
  end

  # Everything since a day, or as far back as Monzo goes, with the newest first. Monzo doesn't list what's in a pot, but
  # the account says what went in and out of it. If older payments stop coming because of a problem, `partly` gives those
  # that did arrive, and `stopped_by` says what it was.
  def transactions(uid, from: nil, browser: {}, partly: false)
    account, pot = uid.split(":")
    names = pots_in(account).to_h { |some| [some["id"], some["name"]] }
    @found[account] ||= find(account, from, partly:)
    payments = @found[account].reject { |payment| declined?(payment) || payment["amount"].zero? }
    payments = payments.select { |payment| pot_of(payment) == pot } if pot
    payments.reverse.map { |payment| describe(payment, names, in_pot: pot.present?) }
  end

  # The day it has everything from, if Monzo wouldn't go back as far as it was asked to. Otherwise nil.
  def reached(uid) = @reached[uid.split(":").first]

  def stopped_by(uid) = @stopped_by[uid.split(":").first]

  # The day from which the last list had everything, so that a payment since then that isn't in it is gone.
  def complete_from(uid) = @complete_from[uid.split(":").first]

  private

  def setting(name) = self.class.settings.fetch(name)

  def describe_account(account)
    {
      "uid" => account["id"], "identification_hash" => account["id"], "currency" => account["currency"].presence || "GBP",
      "details" => (account["type"] == "uk_retail_joint") ? "Monzo joint account" : NAME,
      "account_id" => {"other" => {"identification" => account["account_number"]}}
    }
  end

  def describe_pot(pot, account)
    {"uid" => "#{account["id"]}:#{pot["id"]}", "identification_hash" => pot["id"], "currency" => pot["currency"], "details" => pot["name"], "cash_account_type" => "SVGS"}
  end

  # As EnableBanking would, so that BankPayment understands it. It leaves out the other person's account number.
  def describe(payment, pot_names, in_pot:)
    pot = pot_of(payment)
    minor_units = in_pot ? -payment["amount"] : payment["amount"]
    arriving = minor_units.positive?
    merchant = payment["merchant"].is_a?(Hash) ? payment["merchant"] : {}
    party = if pot
      "#{arriving ? "From" : "To"} #{in_pot ? NAME : pot_names[pot].presence || "a pot"}"
    else
      [merchant["name"], payment.dig("counterparty", "name"), payment["description"]].find(&:present?)
    end
    notes = [payment["notes"], payment["description"]].compact_blank.uniq - [party, pot]
    {
      "entry_reference" => payment["id"],
      "transaction_amount" => amount(minor_units.abs, payment["currency"]),
      "credit_debit_indicator" => arriving ? "CRDT" : "DBIT",
      "status" => settled?(payment) ? "BOOK" : "PDNG",
      "booking_date" => Time.iso8601(payment["created"]).in_time_zone(ZONE).to_date.iso8601,
      (arriving ? "debtor" : "creditor") => {"name" => party},
      "remittance_information" => notes,
      "merchant_category_code" => merchant["atm"] ? CASH_MACHINE : payment.dig("metadata", "mcc").presence,
      "monzo" => payment.slice("scheme", "category", "local_amount", "local_currency").merge("only_old" => only_old?(payment)).compact_blank
    }.compact
  end

  def amount(minor_units, currency) = {"currency" => currency, "amount" => Money.new(minor_units:, currency:).to_plain_s}

  def declined?(payment) = payment["decline_reason"].present?

  # Money moves in and out of pots straight away.
  def settled?(payment) = said_settled?(payment) || only_old?(payment)

  def said_settled?(payment) = payment["settled"].present? || pot_of(payment).present?

  # Whether it only counts as settled because it's been so long.
  def only_old?(payment) = !said_settled?(payment) && Time.iso8601(payment["created"]) <= @settled_before

  def pot_of(payment) = [payment.dig("metadata", "pot_id"), payment["description"]].find { |id| id.to_s.match?(POT) }

  def pots_in(account) = (@pots ||= {})[account] ||= get("/pots", current_account_id: account).fetch("pots")

  # Raw payments, with the oldest first. Monzo refuses to list more than about a year at once, so this starts with what it
  # always gives, and then goes back a piece at a time. It stops where Monzo does, as the full history may be over by then.
  # It always looks back that far, as payments have the day they were made, and a hotel's can take weeks to settle.
  def find(account, from, partly: false)
    give_up_at = now + @time_limit
    start = SHORT_HISTORY.ago.to_date
    from = [from || opened_on(account), start].min
    found = pages(account, start, nil, give_up_at)
    while start > from
      before, start = start, [from, start - PIECE].max
      begin
        found = pages(account, start, before, give_up_at).merge(found)
      rescue BankSource::Error => error
        over = error.code == "MONZO_NOT_APPROVED" || error.code.start_with?("FORBIDDEN")
        raise unless over || partly

        @reached[account] = start = before
        @stopped_by[account] = error unless over
        break
      end
    end
    @complete_from[account] = start
    found.values.sort_by.with_index { |payment, index| [payment["created"], index] }
  end

  # Payments by their ids, from the start of one day until the start of another, or until now. Each page starts after the
  # last payment on the one before.
  def pages(account, from, before, give_up_at)
    found = {}
    # Monzo leaves out what happened exactly then, so it's a second early.
    since = (midnight(from) - 1.second).iso8601
    MOST_PAGES.times do
      page = get("/transactions", account_id: account, since:, **{before: before && midnight(before).iso8601}.compact, limit: PER_PAGE, "expand[]": "merchant").fetch("transactions")
      fresh = page.reject { |payment| found.key?(payment["id"]) }
      fresh.each { |payment| found[payment["id"]] = payment }
      return found if page.size < PER_PAGE || fresh.empty?
      break if now > give_up_at

      since = page.max_by { |payment| payment["created"] }["id"]
    end
    raise BankSource::Error, "TOO_SLOW"
  end

  def midnight(date) = ZONE.local(date.year, date.month, date.day).utc

  def opened_on(account)
    created = get("/accounts").fetch("accounts").find { |some| some["id"] == account }&.dig("created")
    created.present? ? Time.iso8601(created).in_time_zone(ZONE).to_date : BEGINNING
  end

  def get(path, **query)
    path_and_query = query.any? ? "#{path}?#{URI.encode_www_form(query)}" : path
    response, answer = ask_with_token(Net::HTTP::Get, path_and_query, patience(path))
    raise BankSource::Error, problem_with(response, answer) unless response.is_a?(Net::HTTPSuccess)
    raise BankSource::Error, "NO_ANSWER" unless answer.is_a?(Hash)

    answer
  end

  # A token only lasts a few hours, so this gets another if it has run out.
  def ask_with_token(type, path, patience)
    used = tokens["access"]
    response, answer = ask(@address, request(type, path), patience)
    return [response, answer] unless response.is_a?(Net::HTTPUnauthorized)

    renew(used)
    ask(@address, request(type, path), patience)
  end

  # Payments are read in the background, along with whatever is asked after them. The owner waits for everything else.
  def patience(path) = if path == "/transactions"
                         60
                       else
                         [@page_ends_at - now, (@found.any? ? 20 : 0)].max
                       end

  def request(type, path) = type.new(path, {"Authorization" => "Bearer #{tokens["access"]}", "Accept" => "application/json"})

  def tokens = @connection.read_tokens || raise(BankSource::Error, "EXPIRED_SESSION")

  # A refresh token only works once, and ends the access token before it. So only one process may do this at a time, and the
  # others use what it got. The lock is next to the database, as the old and new containers share that during a deploy.
  def renew(used)
    File.open(Rails.root.join("storage/monzo.lock"), File::RDWR | File::CREAT, 0o600) do |file|
      file.flock(File::LOCK_EX)
      @connection.reload
      next if tokens["access"] != used

      response, answer = ask_for_tokens(grant_type: "refresh_token", refresh_token: tokens["refresh"])
      raise BankSource::Error, problem_with(response, answer, otherwise: "EXPIRED_SESSION") unless response.is_a?(Net::HTTPSuccess)

      keep(answer)
    end
  rescue ActiveRecord::RecordNotFound
    # The owner has disconnected it, or approved it again.
    raise BankSource::Error, "EXPIRED_SESSION"
  end

  def ask_for_tokens(**form)
    request = Net::HTTP::Post.new("/oauth2/token", {"Accept" => "application/json"})
    request.set_form_data(client_id: setting(:monzo_client_id), client_secret: setting(:monzo_client_secret), **form)
    ask(@address, request, 20)
  end

  def keep(answer)
    access, refresh = answer.values_at("access_token", "refresh_token") if answer.is_a?(Hash)
    raise BankSource::Error, "NO_ANSWER" if access.blank?
    # Without one, access would end within hours.
    raise BankSource::Error, "MONZO_NOT_CONFIDENTIAL" if refresh.blank?

    @connection.write_tokens({"access" => access, "refresh" => refresh})
  end

  # Gives the code for what went wrong, which is Monzo's own if it isn't one that Tuppence knows, such as
  # BAD_REQUEST_INVALID_TIME_RANGE. `otherwise` is for when Monzo turns down a code or token without saying why.
  def problem_with(response, answer, otherwise: nil)
    words = answer.is_a?(Hash) ? answer.values_at("code", "error").join(" ") : ""
    case words
    when /insufficient_permissions|verification_required/ then return "MONZO_NOT_APPROVED"
    when /invalid_client|bad_client/ then return "MONZO_SETTINGS"
    end

    case response
    when Net::HTTPTooManyRequests then "ASPSP_RATE_LIMIT_EXCEEDED"
    when Net::HTTPServerError then "ASPSP_ERROR"
    when Net::HTTPUnauthorized then otherwise || "EXPIRED_SESSION"
    when Net::HTTPBadRequest then otherwise || own_code(words)
    when Net::HTTPForbidden then "FORBIDDEN_#{own_code(words).delete_prefix("FORBIDDEN_")}"
    else own_code(words)
    end
  end

  def own_code(words) = words.split.first.to_s.upcase.gsub(/[^A-Z]+/, "_")[0, 50].presence || "UNKNOWN"
end
