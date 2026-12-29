# A type of shop, for rules such as "any restaurant or bar is Eating out". Banks give card payments a merchant category
# code (ISO 18245), and there are hundreds of those, so each type gathers the ones that belong together.
#
# Rules keep the key, so don't change or remove one without a migration. A code can only be in one type. Leave out the
# codes in BankPayment::MAYBE_A_PERSON, as those aren't shops.
class ShopType < Data.define(:key, :name, :codes)
  ALL = [
    ["groceries", "Supermarkets and food shops", %w[5411 5422 5441 5451 5499]],
    ["bakeries", "Bakeries", %w[5462]],
    ["eating_out", "Restaurants, cafés and bars", %w[5811 5812 5813 5814]],
    ["alcohol", "Wine and beer shops", %w[5921]],
    ["kiosks", "Newsagents and tobacconists", %w[5993 5994]],
    ["department_stores", "Department stores and discount shops", %w[5300 5309 5310 5311 5331 5399]],
    ["clothes", "Clothes and shoe shops", %w[5137 5139 5611 5621 5631 5641 5651 5655 5661 5681 5691 5697 5698 5699 5948]],
    ["electronics", "Electronics shops", %w[4812 5045 5722 5732 5734 5946]],
    ["home", "Furniture, DIY and garden shops", %w[5039 5072 5074 5200 5211 5231 5251 5261 5712 5713 5714 5718 5719]],
    ["books", "Bookshops and stationers", %w[5111 5192 5942 5943]],
    ["hobbies", "Toy, craft and music shops", %w[5733 5945 5949 5970]],
    ["sports", "Sports and bike shops", %w[5940 5941]],
    ["gifts", "Florists, gift shops and jewellers", %w[5944 5947 5992]],
    ["second_hand", "Second-hand shops", %w[5931 5932 5933]],
    ["pets", "Pet shops and vets", %w[0742 5995]],
    ["chemists", "Chemists", %w[5122 5912]],
    ["health", "Doctors, dentists and opticians", %w[5975 5976 8011 8021 8031 8041 8042 8043 8049 8050 8062 8071 8099]],
    ["beauty", "Hairdressers and beauty", %w[5977 7230 7297 7298]],
    ["laundry", "Laundry and dry cleaning", %w[7210 7211 7216]],
    ["days_out", "Cinemas, concerts, museums and days out", %w[7832 7922 7929 7932 7933 7941 7991 7992 7993 7994 7996 7998 7999]],
    ["gyms", "Gyms and clubs", %w[7997]],
    ["digital", "Games, films, music and apps", %w[5735 5815 5816 5817 5818 7841]],
    ["gambling", "Betting and lotteries", %w[7800 7801 7802 7995]],
    ["public_transport", "Trains, buses and other public transport", %w[4111 4112 4131 4789]],
    ["taxis", "Taxis", %w[4121]],
    ["fuel", "Petrol stations and car charging", %w[5541 5542 5552]],
    ["parking", "Parking and tolls", %w[4784 7523]],
    ["cars", "Garages and car dealers", %w[5511 5521 5531 5532 5533 7531 7534 7535 7538 7542]],
    # The big airlines, car hire companies and hotels have a code each.
    ["car_hire", "Car hire", ["7512", "7513", "7519", *"3351".."3500"]],
    ["flights", "Airlines and travel agents", ["4411", "4511", "4582", "4722", *"3000".."3350"]],
    ["hotels", "Hotels and campsites", ["7011", "7012", "7032", "7033", *"3501".."3999"]],
    ["phones", "Phone, internet and TV companies", %w[4814 4816 4899]],
    ["utilities", "Electricity, gas, water and heating", %w[4900 5983]],
    ["insurance", "Insurance", %w[5960 6300]],
    ["post", "Post offices and couriers", %w[4215 9402]],
    ["education", "Schools, courses and childcare", %w[8211 8220 8241 8244 8249 8299 8351]],
    ["charities", "Charities and places of worship", %w[8398 8661]],
    ["government", "Taxes, fines and public services", %w[9211 9222 9223 9311 9399 9405]],
    ["cash", "Cash machines", %w[6010 6011]]
  ].map { |key, name, codes| new(key:, name:, codes:) }.freeze

  KEYS = ALL.map(&:key).freeze
  BY_KEY = ALL.index_by(&:key).freeze
  BY_CODE = ALL.flat_map { |type| type.codes.map { |code| [code, type] } }.to_h.freeze
  private_constant :BY_KEY, :BY_CODE

  class << self
    def find(key) = BY_KEY[key]

    # Nothing if the bank didn't say, or it's a rare kind of shop.
    def for_code(code) = BY_CODE[code]

    # How many payments out there are of each type, from PayeeSummary, with the most first. It goes by each payment's own
    # code, as rules do, since one payee can have several.
    def tally(payees)
      payees.select { |payee| payee.direction == "out" }.flat_map { |payee| payee.shop_kinds.to_a }
        .group_by { |code, _| for_code(code) }.except(nil)
        .transform_values { |some| some.sum(&:last) }.sort_by { |type, count| [-count, type.name] }
    end
  end
end
