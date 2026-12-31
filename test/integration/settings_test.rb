require "test_helper"

class SettingsTest < ActiveSupport::TestCase
  test "settings come from the environment" do
    settings = settings_with("TUPPENCE_HOST" => "tuppence.example.com", "TUPPENCE_TIME_ZONE" => "Europe/Copenhagen")

    assert_equal "tuppence.example.com", settings.host
    assert_equal "Europe/Copenhagen", settings.time_zone
  end

  test "missing and blank settings use their defaults" do
    [nil, ""].each do |value|
      settings = settings_with("TUPPENCE_HOST" => value, "TUPPENCE_TIME_ZONE" => value)

      assert_equal "localhost", settings.host
      assert_equal "UTC", settings.time_zone
    end
  end

  test "quotes around the list of AI apps come off, as Docker keeps them" do
    settings = settings_with("TUPPENCE_ALLOWED_APPS" => %("https://one.example.com/app https://two.example.com/app"))

    assert_equal ["https://one.example.com/app", "https://two.example.com/app"], settings.allowed_apps
  end

  private

  def settings_with(values)
    before = ENV.to_h.slice(*values.keys)
    ENV.update(values)
    Rails.application.config_for(:tuppence)
  ensure
    values.each_key { |name| ENV[name] = before[name] }
  end
end
