require "net/http"
require "jwt"

# Reads the owner's bank accounts through Enable Banking. docs/BANKS.md explains how to set it up.
#
# It can only read: nothing here asks for payments to be made. The names and codes are from
# https://enablebanking.com/docs/api/reference/
class EnableBanking
  ADDRESS = "https://api.enablebanking.com"
  MOST_PAGES = 1000
  # In seconds. Kamal's proxy gives up on a page after 30, so everything that one page asks for has to fit in this.
  # Reading payments happens in the background, so that can take longer.
  PAGE_LIMIT = 20

  class << self
    def unused? = settings.values.all?(&:blank?)

    # What's wrong with the settings, without repeating them.
    def problem
      missing = settings.select { |_, value| value.blank? }.keys
      if missing.any?
        "This setting is missing: #{missing.map { |name| "TUPPENCE_#{name.upcase}" }.to_sentence}."
      elsif private_key.nil?
        "TUPPENCE_ENABLE_BANKING_KEY isn't a private key that I can read. It should be the whole .pem file, turned into one line with base64."
      end
    end

    def app_id = settings[:enable_banking_app_id]

    def private_key
      key = OpenSSL::PKey::RSA.new(settings[:enable_banking_key].unpack1("m"), "")
      key if key.private?
    rescue OpenSSL::PKey::PKeyError
      nil
    end

    # Where banks send the owner back to. Enable Banking has to know it, exactly.
    def return_address = "#{Rails.configuration.x.root_url}/banks/approved"

    private

    def settings = Rails.configuration.x.tuppence.to_h.slice(:enable_banking_app_id, :enable_banking_key)
  end

  def initialize(address: ADDRESS, time_limit: 5.minutes, page_limit: PAGE_LIMIT)
    @address = URI(address)
    @time_limit = time_limit
    @page_ends_at = now + page_limit
  end

  # Those that work for people rather than companies.
  def banks(country)
    get("/aspsps", country:, psu_type: "personal").fetch("aspsps")
      .select { |bank| bank["psu_types"].to_a.include?("personal") }
  end

  # Gives the address where the owner approves it.
  def start(bank:, country:, valid_until:, state:)
    url = post("/auth",
      access: {valid_until: valid_until.utc.iso8601(6), balances: true, transactions: true},
      aspsp: {name: bank, country:},
      state:,
      redirect_url: self.class.return_address,
      psu_type: "personal").fetch("url")
    raise BankSource::Error, "NO_ANSWER" unless url.start_with?("https://")

    url
  end

  def approve(code) = post("/sessions", code:)

  def close(session_id) = request(Net::HTTP::Delete, "/sessions/#{escape(session_id)}")

  def balances(uid, browser: {}) = get("/accounts/#{escape(uid)}/balances", browser:).fetch("balances")

  # Everything since a day, or as far back as the bank goes.
  def transactions(uid, from: nil, browser: {})
    return all_pages(uid, {strategy: "longest"}, browser) unless from

    begin
      all_pages(uid, {date_from: from.iso8601}, browser)
    rescue BankSource::Error => error
      raise unless error.code == "WRONG_TRANSACTIONS_PERIOD"

      # The bank doesn't go back that far any more, so take what there is.
      all_pages(uid, {date_from: from.iso8601, strategy: "longest"}, browser)
    end
  end

  private

  # A page can be empty and still not be the last.
  def all_pages(uid, query, browser)
    give_up_at = now + @time_limit
    found = []
    key = nil
    MOST_PAGES.times do
      page = get("/accounts/#{escape(uid)}/transactions", browser:, **query, continuation_key: key)
      found.concat(page.fetch("transactions"))
      previous, key = key, page["continuation_key"].presence
      return found if key.nil?
      break if key == previous || now > give_up_at
    end
    raise BankSource::Error, "TOO_SLOW"
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def escape(part) = ERB::Util.url_encode(part)

  def get(path, browser: {}, **query)
    query = query.compact
    path += "?#{query.to_query}" if query.any?
    request(Net::HTTP::Get, path, browser:)
  rescue BankSource::Error => error
    # Some banks need a detail about the owner's browser that Tuppence doesn't have. It's all of them or none.
    raise if error.code != "PSU_HEADER_NOT_PROVIDED" || browser.empty?

    request(Net::HTTP::Get, path)
  end

  def post(path, **body) = request(Net::HTTP::Post, path, body:)

  def request(type, path, browser: {}, body: nil)
    request = type.new(path, {"Authorization" => "Bearer #{token}", "Accept" => "application/json", **browser})
    if body
      request.content_type = "application/json"
      request.body = body.to_json
    end
    patience = path.start_with?("/accounts/") ? 60 : @page_ends_at - now
    raise BankSource::Error, "NO_ANSWER" unless patience.positive?

    response = Net::HTTP.start(@address.host, @address.port, use_ssl: @address.scheme == "https",
      open_timeout: [5, patience].min, read_timeout: patience, max_retries: 0) do |http|
      http.request(request)
    end
    answer = response.body.present? ? JSON.parse(response.body) : {}
    raise BankSource::Error, answer.is_a?(Hash) ? answer["error"] : nil unless response.is_a?(Net::HTTPSuccess)
    raise BankSource::Error, "NO_ANSWER" unless answer.is_a?(Hash)

    answer
  rescue JSON::ParserError, SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError,
    Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError
    raise BankSource::Error, "NO_ANSWER"
  end

  # Says which application is asking, for a few minutes.
  def token
    issued = Time.now.to_i
    JWT.encode({iss: "enablebanking.com", aud: "api.enablebanking.com", iat: issued, exp: issued + 600},
      self.class.private_key, "RS256", {typ: "JWT", kid: self.class.app_id})
  end
end
