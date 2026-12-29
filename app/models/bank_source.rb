# Where payments come from: Enable Banking, which talks to the banks. On your own computer, there's a pretend bank
# until that's set up.
#
# A source only ever reads. It has these methods, and hands over accounts, balances and transactions as Enable Banking
# describes them: https://enablebanking.com/docs/api/reference/
#
#   banks(country), start(bank:, country:, valid_until:, state:), approve(code), close(session_id),
#   balances(uid, browser:), transactions(uid, from:, browser:)
module BankSource
  # Its message is for the owner, so it never repeats what the bank said.
  class Error < StandardError
    ENDED = %w[EXPIRED_SESSION CLOSED_SESSION REVOKED_SESSION].freeze

    MESSAGES = {
      "ASPSP_RATE_LIMIT_EXCEEDED" => "The bank says I've asked too often. Try again in a few hours.",
      "ASPSP_ERROR" => "The bank had a problem. Try again in a little while.",
      "REDIRECT_URI_NOT_ALLOWED" => "Enable Banking doesn't know this copy's address. Add it to your application there, exactly as the guide says.",
      "EXPIRED_AUTHORIZATION_CODE" => "That took too long, so the bank's approval ran out. Try again.",
      "NO_ANSWER" => "I couldn't get an answer. Try again in a little while.",
      "TOO_SLOW" => "The bank took too long to send everything. Try again in a little while."
    }.merge(ENDED.index_with("The bank no longer lets me in. Approve it again.")).freeze

    attr_reader :code

    def initialize(code)
      # Only something shaped like a code counts, as this is shown and logged.
      @code = code.to_s.match?(/\A[A-Z_]{1,60}\z/) ? code.to_s : "UNKNOWN"
      super(MESSAGES.fetch(@code) { "That didn't work (#{@code})." })
    end

    def ended? = ENDED.include?(code)
  end

  class << self
    # Swapped by tests.
    attr_writer :pretend

    # Nil if banks aren't set up.
    def current
      if !EnableBanking.unused?
        EnableBanking.new if EnableBanking.problem.nil?
      elsif Rails.env.local?
        @pretend || PretendBank.new
      end
    end
  end
end
