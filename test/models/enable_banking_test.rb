require "test_helper"
require "socket"

# Talks to a tiny pretend Enable Banking on this computer.
class EnableBankingTest < ActiveSupport::TestCase
  include BankHelpers

  test "each request is signed with the application's key" do
    with_answers([200, {aspsps: [{name: "A", psu_types: ["personal"]}, {name: "B", psu_types: ["business"]}]}]) do |client, asked|
      assert_equal ["A"], client.banks("DK").pluck("name")
      assert_equal "GET /aspsps?country=DK&psu_type=personal HTTP/1.1", asked.first[:line]

      claims, header = JWT.decode(asked.first[:headers]["authorization"].delete_prefix("Bearer "), EnableBanking.private_key.public_key, true, algorithm: "RS256")
      assert_equal "example-app", header["kid"]
      assert_equal ["enablebanking.com", "api.enablebanking.com"], claims.values_at("iss", "aud")
    end
  end

  test "starting an approval" do
    with_answers([200, {url: "https://bank.example.com/approve"}]) do |client, asked|
      assert_equal "https://bank.example.com/approve", client.start(bank: "Example", country: "DK", valid_until: Time.utc(2027, 1, 2), state: "abc")

      sent = JSON.parse(asked.first[:body])
      assert_equal({"name" => "Example", "country" => "DK"}, sent["aspsp"])
      assert_equal "2027-01-02T00:00:00.000000Z", sent["access"]["valid_until"]
      assert_equal "http://localhost:3000/banks/approved", sent["redirect_url"]
      assert_equal ["abc", "personal"], sent.values_at("state", "psu_type")
    end
  end

  test "it follows pages to the end, even past an empty one" do
    with_answers([200, {transactions: [1], continuation_key: "a b"}], [200, {transactions: [], continuation_key: "c"}], [200, {transactions: [2], continuation_key: nil}]) do |client, asked|
      assert_equal [1, 2], client.transactions("uid", browser: {"Psu-Ip-Address" => "203.0.113.7"})
      assert_equal "GET /accounts/uid/transactions?continuation_key=a+b&strategy=longest HTTP/1.1", asked.second[:line]
      assert_equal ["203.0.113.7"], asked.map { |request| request[:headers]["psu-ip-address"] }.uniq
    end
  end

  test "pages that never end" do
    with_answers([200, {transactions: [], continuation_key: "a"}], [200, {transactions: [], continuation_key: "a"}]) do |client, _|
      assert_equal "TOO_SLOW", assert_raises(BankSource::Error) { client.transactions("uid") }.code
    end
  end

  test "a bank that doesn't go back far enough gives what it has" do
    with_answers([422, {error: "WRONG_TRANSACTIONS_PERIOD"}], [200, {transactions: [1]}]) do |client, asked|
      assert_equal [1], client.transactions("uid", from: Date.new(2026, 1, 2))
      assert_match(/date_from=2026-01-02 /, asked.first[:line])
      assert_match(/date_from=2026-01-02&strategy=longest/, asked.second[:line])
    end
  end

  test "a bank that wants more details about the browser gets none" do
    with_answers([422, {error: "PSU_HEADER_NOT_PROVIDED"}], [200, {balances: []}]) do |client, asked|
      assert_equal [], client.balances("uid", browser: {"Psu-Ip-Address" => "203.0.113.7"})
      assert_nil asked.second[:headers]["psu-ip-address"]
    end
  end

  test "problems become something the owner can read" do
    with_answers([401, {error: "EXPIRED_SESSION", message: "secret"}], [500, "<html>"], [400, {error: "Something <odd>"}]) do |client, _|
      error = assert_raises(BankSource::Error) { client.balances("uid") }
      assert_predicate error, :ended?
      assert_equal "NO_ANSWER", assert_raises(BankSource::Error) { client.balances("uid") }.code
      assert_equal "UNKNOWN", assert_raises(BankSource::Error) { client.balances("uid") }.code
    end
  end

  test "an answer that isn't even HTTP" do
    with_answers([nil, ""]) do |client, _|
      assert_equal "NO_ANSWER", assert_raises(BankSource::Error) { client.banks("DK") }.code
    end
  end

  test "one page doesn't wait for one slow answer after another" do
    with_enable_banking do
      server = TCPServer.new("127.0.0.1", 0)
      client = EnableBanking.new(address: "http://127.0.0.1:#{server.addr[1]}", page_limit: 0.3)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      3.times { assert_equal "NO_ANSWER", assert_raises(BankSource::Error) { client.banks("DK") }.code }
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.8
    ensure
      server.close
    end
  end

  test "settings that aren't right, without repeating them" do
    assert_predicate EnableBanking, :unused?
    with_enable_banking(enable_banking_key: "") { assert_match(/missing: TUPPENCE_ENABLE_BANKING_KEY/, EnableBanking.problem) }
    ["not a key", [OpenSSL::PKey::RSA.new(2048).public_to_pem].pack("m0")].each do |key|
      with_enable_banking(enable_banking_key: key) do
        assert_match(/isn't a private key/, EnableBanking.problem)
        assert_no_match(/#{Regexp.escape(key)}/, EnableBanking.problem)
        assert_nil BankSource.current
      end
    end
    with_enable_banking do
      assert_nil EnableBanking.problem
      assert_kind_of EnableBanking, BankSource.current
    end
  end

  private

  def with_answers(*answers)
    server = TCPServer.new("127.0.0.1", 0)
    asked = []
    thread = Thread.new do
      answers.each do |status, body|
        connection = server.accept
        line = connection.gets.strip
        headers = {}
        while (header = connection.gets.strip).present?
          name, value = header.split(": ", 2)
          headers[name.downcase] = value
        end
        asked << {line:, headers:, body: connection.read(headers["content-length"].to_i)}
        body = body.to_json unless body.is_a?(String)
        connection.write("#{status ? "HTTP/1.1 #{status}" : "Nonsense"} Example\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
        connection.close
      end
    end
    with_enable_banking { yield EnableBanking.new(address: "http://127.0.0.1:#{server.addr[1]}"), asked }
  ensure
    thread&.kill
    server&.close
  end
end
