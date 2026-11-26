require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  test "members can't open settings" do
    sign_in_as users(:member)
    get settings_integrations_path
    assert_redirected_to root_path
  end

  test "admin saves and tests an integration" do
    sign_in_as users(:admin)
    get settings_integrations_path
    assert_response :success

    stub_request(:get, "http://radarr:7878/api/v3/system/status").to_return(body: { version: "5.20.0" }.to_json)
    patch settings_integration_path("radarr"), params: { integration: { url: "http://radarr:7878", api_key: "k", enabled: "1" } }
    assert_redirected_to settings_integrations_path(anchor: "radarr")
    assert_equal "ok", Integration.for(:radarr).health.status

    post test_settings_integration_path("radarr")
    assert_equal "Radarr: Connected · 5.20.0", flash[:notice]
  end

  test "admin edits system settings but not env-locked ones" do
    sign_in_as users(:admin)
    get edit_settings_system_path
    assert_response :success

    with_env("SMEP_NFS_HOST" => "10.0.0.1") do
      patch settings_system_path, params: { config: { tmp_dir: "/data/tmp2", nfs_host: "evil" } }
    end
    assert_equal "/data/tmp2", Config.get(:tmp_dir)
    assert_nil Setting[:nfs_host]
  end

  test "health and presets pages render" do
    sign_in_as users(:member)
    get health_path
    assert_response :success
    get edit_preset_path(presets(:balanced))
    assert_response :success
    patch preset_path(presets(:balanced)), params: { preset: { keep_langs: "eng, spa", crf: "20" } }
    assert_equal %w[eng spa], presets(:balanced).reload.keep_langs
  end

  test "users: admin adds a user, can't delete self" do
    sign_in_as users(:admin)
    post settings_users_path, params: { user: { email_address: "kid@example.com", password: "password1", password_confirmation: "password1" } }
    assert User.exists?(email_address: "kid@example.com")
    delete settings_user_path(users(:admin))
    assert User.exists?(users(:admin).id)
  end
end
