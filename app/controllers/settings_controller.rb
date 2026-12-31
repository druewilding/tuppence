# What the owner wants to see. It's kept with their account, so it's the same in every browser they sign in with.
class SettingsController < ApplicationController
  NAMES = {"ai_features" => "AI features", "number_labels" => "Number labels"}.freeze

  def show
  end

  # Each switch sends only its own setting.
  def update
    name, value = params.expect(user: NAMES.keys).to_h.first
    return head :bad_request unless value.in?(%w[true false])

    Current.user.update!(name => value)
    redirect_to settings_path, status: :see_other, notice: "#{NAMES[name]} are #{Current.user[name] ? "on" : "off"} now."
  end
end
