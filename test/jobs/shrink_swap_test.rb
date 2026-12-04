require "test_helper"

class ShrinkSwapTest < ActiveJob::TestCase
  setup do
    skip "ffmpeg/rsync not installed" unless %w[ffmpeg rsync].all? { system("which #{_1}", out: File::NULL) }
    @root = Dir.mktmpdir("smep-swap")
    ENV["SMEP_MEDIA_ROOT"] = "#{@root}/data"
    Config.set(:movie_libraries, "#{@root}/data/movies")
    Config.set(:show_libraries, "#{@root}/data/shows")
    Config.set(:sentinel, "#{@root}/data/.smep-sentinel")
    Config.set(:tmp_dir, "#{@root}/data/.smep/tmp")
    Config.set(:scratch_dir, "#{@root}/scratch")
    Config.set(:scratch_min_free_gb, 0)
    Config.set(:transfer_bwlimit_mbps, 0)
    Config.set(:jellyfin_path_prefix, "/media")
    @torrent_dir = "#{@root}/data/torrents/radarr/Tiny.2020"
    FileUtils.mkdir_p([ "#{@root}/data/movies/Tiny (2020)", "#{@root}/data/.smep/tmp", "#{@root}/scratch", @torrent_dir ])
    @movie = "#{@root}/data/movies/Tiny (2020)/Tiny (2020).mkv"
    system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:duration=3", "-f", "lavfi", "-i", "sine=duration=3",
           "-f", "lavfi", "-i", "sine=frequency=880:duration=3", "-map", "0", "-map", "1", "-map", "2",
           "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "pcm_s16le",
           "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=rus", @movie, exception: true)
    @torrent_copy = "#{@torrent_dir}/tiny.mkv"
    File.link(@movie, @torrent_copy)
    LibraryScan.new.run
    @file = MediaFile.find_by!(path: @movie)
    @file.update!(arr_id: 7, torrent_hash: "abc", torrent_name: "Tiny.2020")
    Integration.for(:radarr).update!(url: "http://radarr", credentials: { "api_key" => "k" })
    Integration.for(:qbittorrent).update!(url: "http://qbit", credentials: {})
    Integration.for(:jellyfin).update!(url: "http://jf", credentials: { "api_key" => "k" })

    @operation = Operation.create!(user: users(:admin), media_file_ids: [ @file.id ])
    @operation.use_preset(presets(:quick), "min_gain_pct" => 0)
    @operation.save!
    perform_enqueued_jobs { @operation.start! }
    @shrink = @operation.shrinks.sole
    assert_equal "ready", @shrink.status, @shrink.error
  end

  teardown do
    ENV.delete("SMEP_MEDIA_ROOT")
    FileUtils.rm_rf(@root) if @root
  end

  def stub_services(content_path: @torrent_dir)
    @radarr_delete = stub_request(:delete, "http://radarr/api/v3/movie/7?deleteFiles=false&addImportExclusion=true")
    stub_request(:get, "http://radarr/api/v3/movie/7").to_return(status: 404)
    torrent = [ { hash: "abc", name: "Tiny.2020", content_path: } ].to_json
    stub_request(:get, "http://qbit/api/v2/torrents/info?hashes=abc").to_return({ body: torrent }, { body: "[]" })
    @qbit_delete = stub_request(:post, "http://qbit/api/v2/torrents/delete").with(body: { hashes: "abc", deleteFiles: "true" })
                                                                             .to_return { FileUtils.rm_rf(@torrent_dir); { status: 200 } }
    @jellyfin = stub_request(:post, "http://jf/Library/Media/Updated")
      .with(body: { Updates: [ { Path: "/media/movies/Tiny (2020)/Tiny (2020).mkv", UpdateType: "Modified" } ] }.to_json).to_return(status: 204)
  end

  test "swap in: untracked, file replaced in place, torrent deleted, Jellyfin told, audit sound" do
    stub_services
    result = File.binread(@shrink.tmp_path)
    old_inode = @file.inode
    perform_enqueued_jobs { @shrink.swap! }

    @shrink.reload
    assert_equal "done", @shrink.status, @shrink.error
    assert_nil @shrink.error, "audit is sound"
    assert_equal result, File.binread(@movie), "the library path now holds the verified result"
    assert_not File.exist?(@shrink.tmp_path)
    assert_not File.exist?(@torrent_copy), "the torrent's copy is gone, so the space is free"
    assert_not Dir.exist?(@shrink.lock_dir)
    assert_requested @radarr_delete
    assert_requested @qbit_delete
    assert_requested @jellyfin
    @file.reload
    assert_not_equal old_inode, @file.inode
    assert_nil @file.arr_id
    assert_nil @file.torrent_hash
    assert_equal [ "eng" ], @file.audio_langs
  end

  test "a library file changed before the swap: stale, nothing touched, result removed" do
    stub_services
    File.write(@movie, "Radarr upgraded this")
    perform_enqueued_jobs { @shrink.swap! }
    assert_equal "stale", @shrink.reload.status
    assert_equal "Radarr upgraded this", File.read(@movie)
    assert_not File.exist?(@shrink.tmp_path)
    assert_not_requested @radarr_delete
  end

  test "a torrent whose files are inside the library is never deleted" do
    stub_services(content_path: "#{@root}/data/movies/Tiny (2020)")
    File.link(@movie, "#{@root}/data/movies/Tiny (2020)/sample.mkv")
    perform_enqueued_jobs { @shrink.swap! }
    @shrink.reload
    assert_equal "needs_attention", @shrink.status
    assert_equal "release", @shrink.stage
    assert_match "Refusing to delete", @shrink.error
    assert_not_requested @qbit_delete
  end

  test "auto-swap goes straight from verified to done" do
    stub_services
    Config.set(:auto_swap, "1")
    @shrink.update!(status: "cancelled")
    perform_enqueued_jobs { CleanupShrinkJob.perform_later(@shrink) }
    operation = Operation.create!(user: users(:admin), media_file_ids: [ @file.id ]).tap { _1.use_preset(presets(:quick), "min_gain_pct" => 0); _1.save! }
    perform_enqueued_jobs { operation.start! }
    assert_equal "done", operation.shrinks.sole.status, operation.shrinks.sole.error
  end

  test "a wrong torrent link (a torrent without files) is not acted on: the torrent holding the old file is found and deleted" do
    stub_services
    @file.update!(torrent_hash: "bad", torrent_name: "Rooted S02E02")
    stub_request(:get, "http://qbit/api/v2/torrents/info?hashes=abc").to_return(body: "[]")
    stub_request(:get, "http://qbit/api/v2/torrents/info?hashes=bad").to_return(body: [ { hash: "bad", name: "Rooted S02E02", content_path: "" } ].to_json)
    stub_request(:get, "http://qbit/api/v2/torrents/info").to_return(body: [
      { hash: "bad", name: "Rooted S02E02", content_path: "", category: "sonarr" },
      { hash: "abc", name: "Tiny.2020", content_path: @torrent_dir, category: "radarr" } ].to_json)
    perform_enqueued_jobs { @shrink.swap! }

    @shrink.reload
    assert_equal "done", @shrink.status, @shrink.error
    assert_nil @shrink.error, "audit is sound"
    assert_requested @qbit_delete
    assert_not File.exist?(@torrent_copy), "the space is free"
    assert_match "doesn't hold this file", @shrink.events.map(&:message).join("\n")
  end

  test "a lost lock stops the swap; restart from scratch takes the stale lock back and prepares again" do
    owner = File.join(@shrink.lock_dir, "owner")
    File.write(owner, "old-container shrink-#{@shrink.id}\n")
    perform_enqueued_jobs { @shrink.swap! }
    assert_equal "needs_attention", @shrink.reload.status
    assert_match "no longer holds the lock", @shrink.error
    assert @shrink.restartable?

    perform_enqueued_jobs { assert @shrink.restart!("admin") }
    assert_equal [ "ready", "return" ], [ @shrink.reload.status, @shrink.stage ], @shrink.error
    assert_equal @shrink.lock_owner, File.read(owner).strip
    assert File.exist?(@shrink.tmp_path)
  end

  test "cancel removes a stale lock but never one held by another active shrink" do
    other = @operation.shrinks.create!(media_file: MediaFile.create!(path: "/x.mkv", library: "movie", size: 1, inode: 999, mtime: Time.current, scanned_at: Time.current))
    owner = File.join(@shrink.lock_dir, "owner")
    File.write(owner, "elsewhere shrink-#{other.id}\n")
    @shrink.update!(status: "needs_attention", stage: "recheck")
    perform_enqueued_jobs { @shrink.cancel!("admin") }
    assert File.exist?(owner), "shrink-#{other.id} is still active"

    other.update!(status: "done")
    perform_enqueued_jobs { CleanupShrinkJob.perform_later(@shrink) }
    assert_not Dir.exist?(@shrink.lock_dir)
  end
end
