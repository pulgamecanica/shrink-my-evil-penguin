require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup { WebMock.disable_net_connect!(allow_localhost: true) }

  KEY_NAMES = { space: " ", escape: "Escape", enter: "Enter", backspace: "Backspace", up: "ArrowUp", down: "ArrowDown" }.freeze

  # Dispatches keydown events the way a key press reaches the page. (ChromeDriver's own key actions
  # drop keystrokes at random in headless mode, which made these tests flaky.)
  def press(*keys)
    keys.each do |key|
      page.execute_script("document.body.dispatchEvent(new KeyboardEvent('keydown', { key: arguments[0], bubbles: true, cancelable: true }))",
                          KEY_NAMES.fetch(key, key.to_s))
    end
  end

  def sign_in(user)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_on "Sign in"
    assert_no_current_path new_session_path
  end
end
