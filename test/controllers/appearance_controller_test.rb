require "test_helper"

class AppearanceControllerTest < ActionDispatch::IntegrationTest
  test "a member saves their own look and the layout uses it" do
    sign_in_as users(:member)
    patch appearance_path, params: { appearance: { theme: "light", network: "lines", background: "soft", intensity: 30 } }
    assert_redirected_to edit_appearance_path
    assert_equal({ "theme" => "light", "network" => "lines", "background" => "soft", "intensity" => 30 }, users(:member).reload.appearance)

    get edit_appearance_path
    assert_select "html[data-theme=light]"
    assert_select "body.bg-soft[data-netdisplay-network-value=lines]"
  end

  test "only admins set everyone's default, and 'Use the default' forgets your own" do
    sign_in_as users(:member)
    patch appearance_path, params: { everyone: 1, appearance: { network: "waves" } }
    assert_nil Setting[:appearance_default]
    patch appearance_path, params: { reset: 1, appearance: { network: "waves" } }
    assert_equal({}, users(:member).reload.appearance)

    sign_in_as users(:admin)
    patch appearance_path, params: { everyone: 1, appearance: { network: "dot", theme: "system" } }
    assert_equal [ "dot", "system" ], Setting[:appearance_default].values_at("network", "theme")
    get edit_appearance_path
    assert_select "html:not([data-theme])"
  end

  test "telemetry answers stale when the worker hasn't sampled" do
    sign_in_as users(:member)
    get telemetry_path
    assert response.parsed_body["stale"]
  end
end
