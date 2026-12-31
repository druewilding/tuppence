module SettingsHelper
  # The names of the connected apps, each one once, as the same app can be connected from several places.
  def connected_app_names = connected_apps.map(&:name).uniq.sort.to_sentence

  # What to ask before turning AI features off, if that would disconnect anything.
  def ai_features_question
    return unless Current.user.ai_features? && connected_apps.any?

    "Turn off AI features? That disconnects #{connected_app_names}, and you'd have to connect #{connected_apps.many? ? "them" : "it"} again if you change your mind."
  end
end
