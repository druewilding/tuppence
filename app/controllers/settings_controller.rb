# What the owner wants to see. It's kept with their account, so it's the same in every browser they sign in with.
class SettingsController < ApplicationController
  NAMES = {"ai_features" => "AI features", "number_labels" => "Number labels"}.freeze

  def show
  end

  # Each part of the page sends only its own setting. The switch for AI features also says which apps it asked about, as another may
  # have connected since the page was opened. If so, nothing changes until the owner has been asked about that one too.
  def update
    name, value = params.expect(user: [*NAMES.keys, "main_currency"]).to_h.first
    return change_main_currency(value) if name == "main_currency"
    return head :bad_request unless value.in?(%w[true false])

    if name == "ai_features" && value == "false" && (missed = apps_not_asked_about).any?
      return redirect_to settings_path, status: :see_other, alert: "AI features are still on, as #{missed.to_sentence} connected since you opened this page. Press the switch again to turn them off."
    end

    Current.user.update!(name => value)
    redirect_to settings_path, status: :see_other, notice: "#{NAMES[name]} are #{Current.user[name] ? "on" : "off"} now."
  end

  private

  # Blank means that they'd rather not have one.
  def change_main_currency(currency)
    return head :bad_request unless currency.blank? || currency.in?(helpers.main_currency_choices)

    Current.user.update!(main_currency: currency.presence)
    redirect_to settings_path, status: :see_other, notice: currency.present? ? "#{Money::NAMES.fetch(currency).upcase_first} come first now." : "You don't have a main currency now."
  end

  def apps_not_asked_about
    asked = Array.wrap(params[:apps]).map(&:to_s)
    Current.user.connected_apps.active.reject { |app| app.id.to_s.in?(asked) }.map(&:name).uniq.sort
  end
end
