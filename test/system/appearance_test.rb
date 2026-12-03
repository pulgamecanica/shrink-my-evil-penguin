require "application_system_test_case"

class AppearanceTest < ApplicationSystemTestCase
  setup do
    File.write(Telemetry.path, { at: Time.current.to_f + 3600, host: "yoga", ping: 12, down: 84_000_000, up: 3_000_000,
                                 history: [ [ 1, 12, 1_000_000, 0 ], [ 2, 12, 84_000_000, 3_000_000 ] ] }.to_json)
    sign_in_through_dom users(:member)
  end

  teardown { FileUtils.rm_f(Telemetry.path) }

  test "picking a style previews it live, Save keeps it" do
    visit edit_appearance_path
    assert_selector "canvas[data-netdisplay-target=waves]", visible: :hidden

    tap find("input[value=waves]", visible: :all)
    assert_selector "canvas[data-netdisplay-target=waves]", visible: true
    type_into find("select[name='appearance[numbers]']"), "always"
    assert_selector "[data-netdisplay-target=pill]", text: "yoga 12 ms · ↓ 84 MB/s · ↑ 3.0 MB/s"
    tap find("input[name='appearance[theme]'][value=light]", visible: :all)
    assert_selector "html[data-theme=light]", visible: :all

    tap find_button("Save")
    assert_text "Only you see this look"
    assert_selector "canvas[data-netdisplay-target=waves]", visible: true
    assert_equal "waves", users(:member).reload.appearance["network"]
  end

  test "the navbar style draws a graph in the top bar" do
    users(:member).update!(appearance: { "network" => "navbar", "numbers" => "always" })
    visit root_path
    assert_selector "[data-netdisplay-target=nav]", text: "12 ms · ↓ 84 MB/s"
    assert_no_selector "[data-netdisplay-target=pill]"
  end
end
