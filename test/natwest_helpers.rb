# Made-up files from NatWest, for an account that doesn't exist.
module NatwestHelpers
  HEADER = "Date, Type, Description, Value, Balance, Account Name, Account Number"

  # Each payment is [date, type, description, value], with the oldest first. The balances follow on from `opening`, and the
  # newest comes first in the file, as NatWest does it.
  def natwest_file(*payments, opening: "100.00", number: "000000-12345678", newest_first: true)
    balance = BigDecimal(opening)
    rows = payments.map do |date, type, description, value|
      balance += BigDecimal(value)
      %(#{date.strftime("%d/%m/%Y")},#{type},"'#{description}",#{value},#{balance.to_s("F")},"'EXAMPLE A","'#{number}",)
    end
    ["", HEADER, "", *(newest_first ? rows.reverse : rows)].join("\r\n")
  end

  def start_import(...) = FileImport.start(user: owner, contents: natwest_file(...))
end
