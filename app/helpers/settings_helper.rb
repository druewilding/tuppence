module SettingsHelper
  # What the main currency can be. The one they've chosen stays, even if its accounts have gone.
  def main_currency_choices = (Current.user.currencies | [Current.user.main_currency_in_database].compact).sort_by { |currency| Money::NAMES.fetch(currency).downcase }

  # The names of the connected apps, each one once, as the same app can be connected from several places.
  def connected_app_names = connected_apps.map(&:name).uniq.sort.to_sentence

  # What to ask before turning AI features off, if that would disconnect anything.
  def ai_features_question
    return unless Current.user.ai_features? && connected_apps.any?

    "Turn off AI features? That disconnects #{connected_app_names}, and you'd have to connect #{connected_apps.many? ? "them" : "it"} again if you change your mind."
  end
end
