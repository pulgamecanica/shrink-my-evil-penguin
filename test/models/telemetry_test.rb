require "test_helper"

class TelemetryTest < ActiveSupport::TestCase
  include ActionCable::TestHelper
  MOUNTSTATS = <<~STATS
    device /dev/sda1 mounted on / with fstype ext4
    device yoga:/srv/data/media mounted on /data with fstype nfs4 statvers=1.1
    \topts:\trw,vers=4.2
    \tbytes:\t1000 20 0 0 5000 700 3 1
    device other:/x mounted on /mnt/x with fstype nfs4 statvers=1.1
    \tbytes:\t1 1 0 0 9 9 0 0
  STATS
  NETDEV = <<~DEV
    Inter-|   Receive                                                |  Transmit
     face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
        lo:  999 1 0 0 0 0 0 0  999 1 0 0 0 0 0 0
      eth0: 4000 10 0 0 0 0 0 0  300 5 0 0 0 0 0 0
  DEV

  teardown { FileUtils.rm_f(Telemetry.path) }

  test "the media disk's NFS mount gives the traffic with the media server" do
    with_env("SMEP_MEDIA_ROOT" => "/data") do
      assert_equal({ host: "yoga", mount: "/data", read: 5000, written: 700, source: "nfs" }, Telemetry.nfs(MOUNTSTATS))
    end
  end

  test "without NFS, all interfaces but loopback are counted" do
    assert_equal({ host: nil, read: 4000, written: 300, source: "network" }, Telemetry.interfaces(NETDEV))
  end

  test "speeds come from the difference with the previous sample, and history is kept" do
    with_env("SMEP_MEDIA_ROOT" => "/data", "SMEP_NFS_HOST" => "127.0.0.1") do
      File.write(Telemetry.path, { at: Time.current.to_f - 2, read: 1000, written: 500, history: [ [ 1, 2, 3, 4 ] ] }.to_json)
      entry = Telemetry.sample(mountstats: MOUNTSTATS, netdev: "")
      assert_in_delta 2000, entry["down"], 50
      assert_in_delta 100, entry["up"], 5
      assert_equal 2, entry["history"].size
      assert_not Telemetry.current["stale"]
    end
  end

  test "each sample is pushed to open pages, without the history they already have" do
    with_env("SMEP_NFS_HOST" => "127.0.0.1") do
      assert_broadcasts("telemetry", 1) { Telemetry.sample(mountstats: MOUNTSTATS, netdev: NETDEV) }
      pushed = broadcasts("telemetry").last.then { JSON.parse(_1) }
      assert_equal %w[at down host ping read source up written], pushed.keys.sort
    end
  end

  test "a missing or old sample is stale" do
    assert Telemetry.current["stale"]
    File.write(Telemetry.path, { at: Time.current.to_f - 60 }.to_json)
    assert Telemetry.current["stale"]
  end
end
