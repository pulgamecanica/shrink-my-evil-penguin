require "test_helper"

class ChecksTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir("smep-data")
    %w[movies shows].each { FileUtils.mkdir_p(File.join(@root, _1)) }
    Config.set(:sentinel, File.join(@root, ".smep-sentinel"))
    Config.set(:tmp_dir, File.join(@root, ".smep/tmp"))
    Config.set(:movie_libraries, File.join(@root, "movies"))
    Config.set(:show_libraries, File.join(@root, "shows"))
    Config.set(:scratch_dir, @root)
    Config.set(:scratch_min_free_gb, 0)
  end

  teardown { FileUtils.rm_rf(@root) }

  def status(key) = HealthCheck.find_by!(key:).status

  test "missing sentinel fails storage and skips everything that needs it" do
    RunHealthChecksJob.perform_now
    assert_equal "fail", status("storage")
    assert_equal "skipped", status("writable")
    assert_equal "skipped", status("same_filesystem")
    assert HealthCheck.storage_offline?
  end

  test "healthy local storage" do
    FileUtils.touch(File.join(@root, ".smep-sentinel"))
    movie = File.join(@root, "movies/a.mkv")
    File.write(movie, "x")
    File.link(movie, File.join(@root, "seed.mkv"))

    RunHealthChecksJob.perform_now
    %w[storage writable same_filesystem hardlinks scratch_disk worker].each { assert_equal "ok", status(_1), _1 }
    assert_equal "skipped", status("integration:radarr")
    assert_equal "skipped", status("nfs")
  end

  test "a hung command times out instead of blocking" do
    assert_raises(Probe::Timeout) { Probe.run("sleep", "5", timeout: 0.2) }
  end

  test "integration check records the error" do
    Integration.for(:radarr).update!(url: "http://radarr:7878", credentials: { "api_key" => "k" })
    stub_request(:get, "http://radarr:7878/api/v3/system/status").to_return(status: 401)
    result = IntegrationCheck.new("radarr").run!
    assert_equal "fail", result.status
    assert_equal "fail", status("integration:radarr")
  end
end
