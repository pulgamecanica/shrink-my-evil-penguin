require "test_helper"

class IntegrationTest < ActiveSupport::TestCase
  def radarr = Integration.for(:radarr)

  test "secrets are encrypted at rest and blank fields keep the saved secret" do
    i = radarr
    i.assign_form(ActionController::Parameters.new(url: "http://radarr:7878", api_key: "k1").permit!)
    i.save!
    raw = Integration.connection.select_value("SELECT credentials FROM integrations WHERE kind = 'radarr'")
    assert_not_includes raw, "k1"

    i = radarr
    i.assign_form(ActionController::Parameters.new(url: "http://radarr:7878", api_key: "").permit!)
    i.save!
    assert_equal "k1", radarr.value("api_key")
    assert radarr.active?
  end

  test "environment wins and locks the field" do
    with_env("SMEP_RADARR_URL" => "http://env:7878", "SMEP_RADARR_API_KEY" => "envkey") do
      assert_equal "http://env:7878", radarr.value("url")
      assert radarr.locked?("api_key")
      assert radarr.configured?
    end
  end

  test "qbittorrent works without a login" do
    i = Integration.for(:qbittorrent)
    i.url = "http://qbit:8080"
    assert i.configured?
  end

  test "an undecryptable secret reads as empty instead of raising" do
    radarr.update!(url: "http://radarr:7878", credentials: { "api_key" => "k1" })
    Integration.connection.execute(%(UPDATE integrations SET credentials = '{"p":"garbage","h":{"iv":"x","at":"y"}}'))
    i = radarr
    assert_nil i.value("api_key")
    assert i.credentials_unreadable?
  end
end
