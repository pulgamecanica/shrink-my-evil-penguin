require "test_helper"

class ShrinkPipelineTest < ActiveJob::TestCase
  setup do
    skip "ffmpeg/rsync not installed" unless %w[ffmpeg rsync].all? { system("which #{_1}", out: File::NULL) }
    @root = Dir.mktmpdir("smep-pipeline")
    ENV["SMEP_MEDIA_ROOT"] = "#{@root}/data"
    Config.set(:movie_libraries, "#{@root}/data/movies")
    Config.set(:show_libraries, "#{@root}/data/shows")
    Config.set(:tmp_dir, "#{@root}/data/.smep/tmp")
    Config.set(:scratch_dir, "#{@root}/scratch")
    Config.set(:scratch_min_free_gb, 0)
    Config.set(:transfer_bwlimit_mbps, 0)
    FileUtils.mkdir_p([ "#{@root}/data/movies/Tiny (2020)", "#{@root}/data/.smep/tmp", "#{@root}/scratch" ])
    @movie = "#{@root}/data/movies/Tiny (2020)/Tiny (2020).mkv"
    system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:duration=3", "-f", "lavfi", "-i", "sine=duration=3",
           "-f", "lavfi", "-i", "sine=frequency=880:duration=3", "-map", "0", "-map", "1", "-map", "2",
           "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "pcm_s16le",
           "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=rus", @movie, exception: true)
    LibraryScan.new.run
    @file = MediaFile.find_by!(path: @movie)
    @operation = Operation.create!(user: users(:admin), media_file_ids: [ @file.id ])
    @operation.use_preset(presets(:quick), "min_gain_pct" => 0)
    @operation.save!
  end

  teardown do
    ENV.delete("SMEP_MEDIA_ROOT")
    FileUtils.rm_rf(@root) if @root
  end

  test "preflight → fetch → encode → verify → return, without touching the library" do
    original = File.binread(@movie)
    perform_enqueued_jobs { @operation.start! }

    shrink = @operation.shrinks.sole
    assert_equal "ready", shrink.status, shrink.error
    assert File.exist?(shrink.tmp_path), "result waits on the media disk"
    assert_not Dir.exist?(shrink.work_dir), "scratch is cleaned"
    assert Dir.exist?(shrink.lock_dir), "the file stays locked until the swap"
    assert_equal original, File.binread(@movie), "the library file is untouched"

    probe = JSON.parse(`ffprobe -v error -print_format json -show_streams "#{shrink.tmp_path}"`)
    audio = probe["streams"].select { _1["codec_type"] == "audio" }
    assert_equal [ "eng" ], audio.map { _1.dig("tags", "language") }
    assert_equal %w[preflight fetch encode verify return], shrink.events.map(&:stage).uniq

    perform_enqueued_jobs do
      shrink.update!(status: "cancelled")
      CleanupShrinkJob.perform_later(shrink)
    end
    assert_not File.exist?(shrink.tmp_path)
    assert_not Dir.exist?(shrink.lock_dir)
  end

  test "a dropped track longer than the kept ones doesn't fail the duration check" do
    long = "#{@root}/long.mkv"
    system("ffmpeg", "-v", "error", "-i", @movie, "-f", "lavfi", "-i", "sine=duration=6", "-map", "0:0", "-map", "0:1", "-map", "1",
           "-c:v", "copy", "-c:a", "pcm_s16le", "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=rus", long, exception: true)
    FileUtils.mv(long, @movie)
    LibraryScan.new.run
    assert_operator @file.reload.duration, :>, 5

    perform_enqueued_jobs { @operation.start! }
    shrink = @operation.shrinks.sole
    assert_equal "ready", shrink.status, shrink.error
  end

  test "an .m2ts whose kept streams report no duration is measured by its last packets" do
    m2ts = "#{@root}/data/movies/Tiny (2020)/Tiny (2020).m2ts"
    FileUtils.rm(@movie)
    system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:duration=3", "-f", "lavfi", "-i", "sine=duration=3",
           "-f", "lavfi", "-i", "sine=frequency=880:duration=6", "-map", "0", "-map", "1", "-map", "2", "-c:v", "libx264", "-preset", "ultrafast",
           "-c:a", "ac3", "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=rus", m2ts, exception: true)
    LibraryScan.new.run
    file = MediaFile.find_by!(path: m2ts)
    assert_operator file.duration, :>, 5
    probe = file.probe.merge("streams" => file.probe["streams"].map { _1.except("duration", "tags") }) # like the Blu-ray: duration=N/A
    file.update_columns(probe:)

    operation = Operation.create!(user: users(:admin), media_file_ids: [ file.id ])
    operation.use_preset(presets(:quick), "min_gain_pct" => 0)
    operation.save!
    perform_enqueued_jobs { operation.start! }
    shrink = operation.shrinks.sole
    assert_equal "ready", shrink.status, shrink.error
  end

  test "an unexpected error leaves the shrink retryable, not stuck as running" do
    original = Stage.method(:for)
    Stage.define_singleton_method(:for) { |_| raise NameError, "boom" }
    perform_enqueued_jobs { @operation.start! }
    shrink = @operation.shrinks.sole
    assert_equal "needs_attention", shrink.status
    assert_match "NameError: boom", shrink.error
  ensure
    Stage.define_singleton_method(:for, original) if original
  end

  test "a file replaced since the scan ends as stale and nothing is kept" do
    File.write(@movie, "replaced by Radarr")
    perform_enqueued_jobs { @operation.start! }
    shrink = @operation.shrinks.sole
    assert_equal "stale", shrink.status
    assert_not Dir.exist?(shrink.work_dir)
  end

  test "another machine holding the lock stops the shrink with a clear message" do
    lock = File.join(File.dirname(Config.get(:tmp_dir)), "locks", @file.inode.to_s)
    FileUtils.mkdir_p(lock)
    File.write(File.join(lock, "owner"), "mini shrink-99\n")
    perform_enqueued_jobs { @operation.start! }
    shrink = @operation.shrinks.sole
    assert_equal "needs_attention", shrink.status
    assert_match "Locked by mini shrink-99", shrink.error
  end
end
