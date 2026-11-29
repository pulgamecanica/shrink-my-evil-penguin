require "test_helper"

class ReplaceTest < ActiveJob::TestCase
  setup do
    skip "ffmpeg/rsync not installed" unless %w[ffmpeg rsync].all? { system("which #{_1}", out: File::NULL) }
    @root = Dir.mktmpdir("smep-replace")
    ENV["SMEP_MEDIA_ROOT"] = "#{@root}/data"
    Config.set(:movie_libraries, "#{@root}/data/movies")
    Config.set(:show_libraries, "#{@root}/data/shows")
    Config.set(:sentinel, "#{@root}/data/.smep-sentinel")
    Config.set(:tmp_dir, "#{@root}/data/.smep/tmp")
    Config.set(:scratch_dir, "#{@root}/scratch")
    @torrent_dir = "#{@root}/data/torrents/radarr/Tiny.2020"
    Config.set(:transfer_bwlimit_mbps, 0)
    @upload_dir = File.join(Shrink::UPLOADS, SecureRandom.hex(32))
    FileUtils.mkdir_p([ "#{@root}/data/movies/Tiny (2020)", "#{@root}/data/.smep/tmp", @upload_dir, @torrent_dir ])
    @movie = "#{@root}/data/movies/Tiny (2020)/Tiny (2020).mkv"
    @download = "#{@upload_dir}/tiny.small.mkv"
    movie(@movie, "eng", "rus")
    movie(@download, "eng")
    File.link(@movie, "#{@torrent_dir}/tiny.mkv")
    LibraryScan.new.run
    @file = MediaFile.find_by!(path: @movie)
    @file.update!(arr_id: 7, torrent_hash: "abc", torrent_name: "Tiny.2020")
    Integration.for(:radarr).update!(url: "http://radarr", credentials: { "api_key" => "k" })
    Integration.for(:qbittorrent).update!(url: "http://qbit", credentials: {})
    stub_request(:get, "http://radarr/api/v3/config/naming").to_return(body: { renameMovies: false }.to_json)
  end

  teardown do
    ENV.delete("SMEP_MEDIA_ROOT")
    FileUtils.rm_rf([ @root, @upload_dir ].compact)
  end

  def movie(path, *langs)
    inputs = langs.flat_map { [ "-f", "lavfi", "-i", "sine=duration=3" ] }
    maps = langs.each_index.flat_map { [ "-map", (_1 + 1).to_s ] }
    meta = langs.each_with_index.flat_map { |lang, i| [ "-metadata:s:a:#{i}", "language=#{lang}" ] }
    system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:duration=3", *inputs, "-map", "0", *maps,
           "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", *meta, path, exception: true)
  end

  def replace(path) = Operation.create!(user: users(:admin), media_file_ids: [ @file.id ], status: "confirmed").shrinks.create!(media_file: @file, replacement_path: path)

  def stub_apply
    stub_request(:delete, "http://radarr/api/v3/movie/7?deleteFiles=false&addImportExclusion=true")
    stub_request(:get, "http://radarr/api/v3/movie/7").to_return(status: 404)
    torrent = [ { hash: "abc", name: "Tiny.2020", content_path: @torrent_dir } ].to_json
    stub_request(:get, "http://qbit/api/v2/torrents/info?hashes=abc").to_return({ body: torrent }, { body: "[]" })
    stub_request(:post, "http://qbit/api/v2/torrents/delete").to_return { FileUtils.rm_rf(@torrent_dir); { status: 200 } }
  end

  test "checked, waits as ready, then swaps in and deletes the old torrent" do
    qbit_delete = stub_apply
    shrink = replace(@download)
    perform_enqueued_jobs { AdvanceShrinkJob.perform_later(shrink, "preflight") }
    shrink.reload
    assert_equal [ "ready", "return" ], [ shrink.status, shrink.stage ], shrink.error
    assert File.exist?(shrink.tmp_path), "the upload waits on the media disk"
    assert_not Dir.exist?(@upload_dir), "and no longer takes space on the app's disk"
    assert_equal [ [ "eng" ], [ "eng", "rus" ] ], [ shrink.snapshot.dig("replacement", "audio"), shrink.snapshot.dig("original", "audio") ].map { |a| a.map { _1["lang"] } }

    new_bytes = File.binread(shrink.tmp_path)
    perform_enqueued_jobs { shrink.swap! }
    shrink.reload
    assert_equal "done", shrink.status, shrink.error
    assert_nil shrink.error, "audit is sound"
    assert_equal new_bytes, File.binread(@movie)
    assert_not File.exist?("#{@torrent_dir}/tiny.mkv"), "the old torrent's copy is gone, so the space is free"
    assert_requested qbit_delete
    assert_equal [ "eng" ], @file.reload.audio_langs
  end

  test "with auto-swap on it goes straight to done" do
    Config.set(:auto_swap, "1")
    stub_apply
    new_bytes = File.binread(@download)
    shrink = replace(@download)
    perform_enqueued_jobs { AdvanceShrinkJob.perform_later(shrink, "preflight") }
    assert_equal "done", shrink.reload.status, shrink.error
    assert_nil shrink.error
    assert_equal new_bytes, File.binread(@movie)
  end

  test "an upload that doesn't read through stops before anything changes, and cancelling removes it" do
    File.write(@download, "not a movie")
    shrink = replace(@download)
    perform_enqueued_jobs { AdvanceShrinkJob.perform_later(shrink, "preflight") }
    assert_equal [ "needs_attention", "import" ], [ shrink.reload.status, shrink.stage ]
    assert_not File.exist?(shrink.tmp_path)

    shrink.update!(status: "cancelled")
    perform_enqueued_jobs { CleanupShrinkJob.perform_later(shrink) }
    assert_not Dir.exist?(@upload_dir)
    assert_not Dir.exist?(shrink.lock_dir)
  end

  test "another container renames the file: new name in, old name gone, Jellyfin told about both" do
    Config.set(:sentinel, "#{@root}/data/.smep-sentinel")
    Config.set(:jellyfin_path_prefix, "/media")
    Integration.for(:jellyfin).update!(url: "http://jf", credentials: { "api_key" => "k" })
    stub_request(:delete, "http://radarr/api/v3/movie/7?deleteFiles=false&addImportExclusion=true")
    stub_request(:get, "http://radarr/api/v3/movie/7").to_return(status: 404)
    torrent = [ { hash: "abc", name: "Tiny.2020", content_path: @torrent_dir } ].to_json
    stub_request(:get, "http://qbit/api/v2/torrents/info?hashes=abc").to_return({ body: torrent }, { body: "[]" })
    stub_request(:post, "http://qbit/api/v2/torrents/delete").to_return { FileUtils.rm_rf(@torrent_dir); { status: 200 } }
    jellyfin = stub_request(:post, "http://jf/Library/Media/Updated").with(body: { Updates: [
      { Path: "/media/movies/Tiny (2020)/Tiny (2020).mkv", UpdateType: "Deleted" },
      { Path: "/media/movies/Tiny (2020)/Tiny (2020).mp4", UpdateType: "Created" } ] }.to_json).to_return(status: 204)

    upload = "#{@upload_dir}/tiny.small.mp4"
    movie(upload, "eng")
    shrink = replace(upload)
    perform_enqueued_jobs { AdvanceShrinkJob.perform_later(shrink, "preflight") }
    assert_equal "ready", shrink.reload.status, shrink.error
    assert shrink.renames?
    new_bytes = File.binread(shrink.tmp_path)

    perform_enqueued_jobs { shrink.swap! }
    shrink.reload
    renamed = "#{@root}/data/movies/Tiny (2020)/Tiny (2020).mp4"
    assert_equal "done", shrink.status, shrink.error
    assert_nil shrink.error, "audit is sound"
    assert_equal new_bytes, File.binread(renamed)
    assert_not File.exist?(@movie), "the old name is gone"
    assert_not File.exist?("#{@torrent_dir}/tiny.mkv"), "and so is the torrent, so the space is free"
    assert_equal [ renamed, "mp4" ], [ @file.reload.path, @file.container ]
    assert_requested jellyfin
  end

  test "a rename onto a name that's already in the library stops at preflight" do
    upload = "#{@upload_dir}/tiny.small.mp4"
    movie(upload, "eng")
    File.write("#{@root}/data/movies/Tiny (2020)/Tiny (2020).mp4", "another version")
    shrink = replace(upload)
    perform_enqueued_jobs { AdvanceShrinkJob.perform_later(shrink, "preflight") }
    assert_equal [ "needs_attention", "preflight" ], [ shrink.reload.status, shrink.stage ]
    assert_match "already exists", shrink.error
  end
end
