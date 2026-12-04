require "test_helper"

class AppearanceTest < ActiveSupport::TestCase
  test "only known choices are kept" do
    cleaned = Appearance.clean("network" => "waves", "theme" => "neon", "intensity" => "250", "follow_reduced_motion" => "0", "evil" => "x")
    assert_equal({ "network" => "waves", "intensity" => 100, "follow_reduced_motion" => false }, cleaned)
  end

  test "a user's choices sit on top of the admin's default" do
    Setting[:appearance_default] = { "theme" => "light", "network" => "dot" }
    user = users(:member)
    user.update!(appearance: { "network" => "waves" })
    assert_equal [ "light", "waves", 60 ], Appearance.for(user).values_at("theme", "network", "intensity")
  end
end
