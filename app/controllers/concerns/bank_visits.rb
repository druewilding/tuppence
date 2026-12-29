# Tells the bank that the owner is here and asking. Otherwise banks count it as an automatic fetch, and only allow a few
# of those a day.
module BankVisits
  extend ActiveSupport::Concern

  HEADERS = {"Psu-User-Agent" => "User-Agent", "Psu-Accept" => "Accept", "Psu-Accept-Language" => "Accept-Language", "Psu-Accept-Encoding" => "Accept-Encoding"}.freeze

  private

  # Empty on the owner's own computer, where there's no address that means anything to a bank.
  def browser_for_bank
    address = IPAddr.new(request.remote_ip)
    return {} if address.loopback? || address.private? || address.link_local?

    {"Psu-Ip-Address" => address.to_s, **HEADERS.transform_values { |name| request.headers[name] }}.compact_blank
  rescue IPAddr::Error
    {}
  end
end
