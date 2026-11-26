require "test_helper"

class OnboardingControllerTest < ActionDispatch::IntegrationTest
  setup do
    Session.delete_all
    User.delete_all
  end

  test "every page sends you to onboarding while no account exists" do
    get presets_path
    assert_redirected_to onboarding_path
  end

  test "without the token there is no account form" do
    get onboarding_path
    assert_response :success
    assert_select "form", 0

    post onboarding_path, params: { user: { email_address: "a@b.c", password: "password1", password_confirmation: "password1" } }
    assert_equal 0, User.count
  end

  test "the first account becomes admin, then onboarding walks the settings and finishes" do
    get onboarding_path(token: SetupToken.value)
    assert_select "form"

    post onboarding_path, params: { user: { email_address: "Me@Example.com", password: "password1", password_confirmation: "password1" } }
    assert_redirected_to settings_integrations_path
    assert User.sole.admin?

    follow_redirect!
    assert_select ".steps"

    post finish_onboarding_path
    assert_redirected_to root_path
    assert Setting[:onboarded_at].present?

    get onboarding_path
    assert_redirected_to root_path
  end
end
