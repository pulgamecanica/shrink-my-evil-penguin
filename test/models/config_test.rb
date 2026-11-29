require "test_helper"

class ConfigTest < ActiveSupport::TestCase
  test "falls back to defaults" do
    assert_equal [ "/data/movies" ], Config.get(:movie_libraries)
    assert_equal :default, Config.source(:movie_libraries)
  end

  test "database value beats default, env beats database" do
    Config.set(:transfer_bwlimit_mbps, "25")
    assert_equal 25, Config.get(:transfer_bwlimit_mbps)
    assert_equal :saved, Config.source(:transfer_bwlimit_mbps)

    with_env("SMEP_TRANSFER_BWLIMIT_MBPS" => "10") do
      assert_equal 10, Config.get(:transfer_bwlimit_mbps)
      assert Config.locked?(:transfer_bwlimit_mbps)
      assert_raises(ArgumentError) { Config.set(:transfer_bwlimit_mbps, 5) }
    end
  end

  test "lists are split on commas" do
    Config.set(:movie_libraries, "/data/movies, /data/kids ,")
    assert_equal [ "/data/movies", "/data/kids" ], Config.get(:movie_libraries)
  end

  test "encode slots are env only" do
    assert Config.locked?(:encode_slots)
    Setting[:encode_slots] = 9
    assert_equal 1, Config.get(:encode_slots)
    with_env("SMEP_ENCODE_SLOTS" => "2") { assert_equal 2, Config.get(:encode_slots) }
  end

  test "unknown keys raise" do
    assert_raises(KeyError) { Config.get(:nope) }
  end

  test "the media root moves every path default with it, read when asked" do
    assert_equal [ "/data/movies" ], Config.get(:movie_libraries)
    with_env("SMEP_MEDIA_ROOT" => "/media/") do
      assert_equal "/media", Config.get(:media_root)
      assert_equal [ "/media/movies" ], Config.get(:movie_libraries)
      assert_equal "/media/.smep/tmp", Config.get(:tmp_dir)
      assert_equal "/media", Config.get(:jellyfin_path_prefix)
      assert_equal "/scratch", Config.get(:scratch_dir)
      assert Config.locked?(:media_root)
    end
    assert_equal "/data/.smep-sentinel", Config.get(:sentinel)
  end
end
