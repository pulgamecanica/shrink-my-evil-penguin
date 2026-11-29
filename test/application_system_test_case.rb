require "test_helper"
require "capybara/selenium/driver"

# Chrome 158 rejects Capybara 3.40's Storage.clearDataForOrigin with origin "*": clear the app's own origin instead.
Capybara::Selenium::Driver::ChromeDriver.prepend(Module.new do
  def execute_cdp(cmd, params = {})
    params = params.merge(origin: Capybara.current_session.server.base_url) if cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
    super
  end
end)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup { WebMock.disable_net_connect!(allow_localhost: true) }

  KEY_NAMES = { space: " ", escape: "Escape", enter: "Enter", backspace: "Backspace", up: "ArrowUp", down: "ArrowDown" }.freeze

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
