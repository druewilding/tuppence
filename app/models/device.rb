# A short name for a browser, such as "Safari on iPhone", so the owner can recognise it in a list.
module Device
  BROWSERS = {"Edg" => "Edge", "OPR/" => "Opera", "Firefox/" => "Firefox", "FxiOS" => "Firefox",
              "CriOS" => "Chrome", "Chrome/" => "Chrome", "Safari/" => "Safari"}.freeze
  SYSTEMS = {"iPhone" => "iPhone", "iPad" => "iPad", "Android" => "Android", "Windows" => "Windows",
             "Macintosh" => "Mac", "CrOS" => "Chromebook", "Linux" => "Linux"}.freeze

  def self.name_for(user_agent)
    browser, system = [BROWSERS, SYSTEMS].map do |names|
      names.find { |sign, _| user_agent.to_s.include?(sign) }&.last
    end
    [browser || "A browser", system].compact.join(" on ")
  end
end
