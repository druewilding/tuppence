require "net/http"

# Sends a request to wherever payments come from, and reads the JSON it answers with.
module AsksBanks
  private

  # Gives the response, and what's in it. Waits for at most `patience` seconds at a time.
  def ask(address, request, patience)
    raise BankSource::Error, "NO_ANSWER" unless patience.positive?

    response = Net::HTTP.start(address.host, address.port, use_ssl: address.scheme == "https",
      open_timeout: [5, patience].min, read_timeout: patience, max_retries: 0) do |http|
      http.request(request)
    end
    [response, response.body.present? ? JSON.parse(response.body) : {}]
  rescue JSON::ParserError, SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError,
    Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError
    raise BankSource::Error, "NO_ANSWER"
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
