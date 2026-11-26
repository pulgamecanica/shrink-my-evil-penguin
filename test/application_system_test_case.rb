require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup { WebMock.disable_net_connect!(allow_localhost: true) }

  # Types like a real keyboard into whatever has focus (sending keys to <body> drops some in Chrome).
  def press(*keys) = page.driver.browser.action.send_keys(*keys).perform

  def sign_in(user)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_on "Sign in"
    assert_no_current_path new_session_path
  end
end
