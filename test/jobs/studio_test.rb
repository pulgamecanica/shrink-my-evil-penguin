require "test_helper"

class StudioJobsTest < ActiveJob::TestCase
  setup do
    skip "ffmpeg not installed" unless system("which ffmpeg", out: File::NULL)
    @root = Dir.mktmpdir("smep-studio")
    ENV["SMEP_MEDIA_ROOT"] = "#{@root}/data"
    Config.set(:movie_libraries, "#{@root}/data/movies")
    Config.set(:show_libraries, "#{@root}/data/shows")
    dir = "#{@root}/data/movies/Tiny (2020)"
    FileUtils.mkdir_p(dir)
    @video = "#{dir}/Tiny (2020).mkv"
    File.write("#{@root}/in.srt", "1\n00:00:00,500 --> 00:00:01,500\nHola\n")
    system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x120:duration=3", "-f", "lavfi", "-i", "sine=duration=3",
           "-i", "#{@root}/in.srt", "-map", "0", "-map", "1", "-map", "2", "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac",
           "-c:s", "srt", "-metadata:s:s:0", "language=spa", @video, exception: true)
    File.write("#{dir}/Tiny (2020).en.srt", "1\n00:00:01,000 --> 00:00:02,000\nHello\n")
    LibraryScan.new.run
    @file = MediaFile.find_by!(path: @video)
  end

  teardown do
    ENV.delete("SMEP_MEDIA_ROOT")
    FileUtils.rm_rf([ @root, (Studio.dir(@file) if @file) ].compact)
  end

  test "prepare extracts embedded text tracks, reads sidecars and draws the waveform" do
    StudioPrepareJob.perform_now(@file)
    manifest = Studio.manifest(@file)
    assert_equal "ready", manifest["state"]
    embedded = manifest["tracks"].find { _1["kind"] == "embedded" }
    sidecar = manifest["tracks"].find { _1["kind"] == "sidecar" }
    assert_equal "spa", embedded["lang"]
    assert_match "Hola", File.read(Studio.dir(@file).join(embedded["file"]))
    assert_equal [ "eng", "Tiny (2020).en.srt" ], sidecar.values_at("lang", "name")
    assert_match "Hello", File.read(Studio.dir(@file).join(sidecar["file"]))
    assert_operator File.size(Studio.dir(@file).join("peaks.bin")), :>=, 50
  end

  test "SAMI and MicroDVD files are converted, using the video's frame rate, and never overwritten" do
    File.write(@video.sub(".mkv", ".fr.sub"), "{25}{50}Bonjour\n{50}{60}Salut\n{61}{70}Merci\n")
    File.write(@video.sub(".mkv", ".ko.smi"), "<SAMI><BODY><SYNC Start=1000><P Class=KRCC>Annyeong<SYNC Start=2000><P Class=KRCC>&nbsp;</BODY></SAMI>")
    StudioPrepareJob.perform_now(@file)
    tracks = Studio.manifest(@file)["tracks"].index_by { _1["lang"] }
    assert_match(/00:00:01,000 --> 00:00:02,000\s+Bonjour/, File.read(Studio.dir(@file).join(tracks["fra"]["file"])))
    assert_match "Annyeong", File.read(Studio.dir(@file).join(tracks["kor"]["file"]))
    assert_nil tracks["fra"]["path"]
  end

  test "with Jellyfin, subtitles and the waveform come from Jellyfin instead of reading the file" do
    Integration.for(:jellyfin).update!(url: "http://jf", credentials: { "api_key" => "k" })
    @file.update!(jellyfin_id: "abc")
    index = Studio.embedded_tracks(@file).first["index"]
    stub_request(:get, "http://jf/Videos/abc/abc/Subtitles/#{index}/0/Stream.srt").to_return(body: "1\n00:00:00,500 --> 00:00:01,500\nDesde Jellyfin\n")
    samples = ([ 1000 ] * 400 + [ -32_768 ] * 400).pack("s<*")
    stub_request(:get, %r{http://jf/Audio/abc/stream.wav}).to_return(body: ("R" * 44) + samples)
    stub_request(:delete, %r{http://jf/Videos/ActiveEncodings})
    external = { "Type" => "Subtitle", "IsExternal" => true, "IsTextSubtitleStream" => true, "Codec" => "subrip", "Language" => "eng" }
    beside = Studio.jellyfin_path(File.join(File.dirname(@video), "Tiny (2020).en.srt"))
    stub_request(:get, %r{http://jf/Items\?.*Ids=abc}).to_return(body: { Items: [ { MediaStreams: [
      external.merge("Index" => 7, "Path" => "/config/metadata/abc/Tiny (2020).eng.srt"), external.merge("Index" => 8, "Path" => beside),
      { "Type" => "Subtitle", "IsExternal" => false, "Index" => index } ] } ] }.to_json)
    stub_request(:get, "http://jf/Videos/abc/abc/Subtitles/7/0/Stream.srt").to_return(body: "1\n00:00:00,500 --> 00:00:01,500\nDownloaded\n")

    StudioPrepareJob.perform_now(@file)
    manifest = Studio.manifest(@file)
    assert_equal [ "ready", "done", "peaks.bin" ], manifest.values_at("state", "waveform", "peaks")
    assert_match "Desde Jellyfin", File.read(Studio.dir(@file).join("e#{index}.srt"))
    assert_equal [ 7, 255 ], File.binread(Studio.dir(@file).join("peaks.bin")).bytes
    downloaded = manifest["tracks"].select { _1["kind"] == "jellyfin" }.sole
    assert_equal [ "eng", "Tiny (2020).eng.srt", nil ], downloaded.values_at("lang", "name", "path")
    assert_match "Downloaded", File.read(Studio.dir(@file).join(downloaded["file"]))

    stub_request(:get, %r{http://jf/Items}).to_return(status: 500)
    StudioPrepareJob.perform_now(@file)
    assert_includes Studio.manifest(@file)["tracks"], downloaded, "a Jellyfin hiccup keeps the known ones"
  end

  test "opening a title twice queues one job" do
    assert_enqueued_jobs(1, only: StudioPrepareJob) do
      Studio.prepare(@file)
      Studio.prepare(@file)
    end
    assert_equal "queued", Studio.manifest(@file)["state"]
  end

  test "a title already read opens straight away and only refreshes its sidecars in the background" do
    StudioPrepareJob.perform_now(@file)
    assert_enqueued_jobs(1, only: StudioPrepareJob) { 2.times { Studio.prepare(@file) } }
    assert_equal [ "ready", true ], Studio.manifest(@file).values_at("state", "refreshing")
    StudioPrepareJob.perform_now(@file)
    assert_equal [ "ready", nil ], Studio.manifest(@file).values_at("state", "refreshing")
  end

  test "saving writes the sidecar in one step and keeps the original as a version" do
    path = File.join(File.dirname(@video), "Tiny (2020).en.srt")
    version = SubtitleVersion.create!(media_file: @file, path:, body: "1\n00:00:01,000 --> 00:00:02,000\nHello there\n")
    WriteSidecarJob.perform_now(version)
    assert_equal "written", version.reload.status
    assert_equal version.body, File.read(path)
    assert_not File.exist?("#{path}.smep-part")
    original = SubtitleVersion.where(path:).where.not(id: version.id).sole
    assert_match "Hello", original.body
    assert_enqueued_with(job: StudioPrepareJob)

    again = SubtitleVersion.create!(media_file: @file, path:, body: "1\n00:00:01,000 --> 00:00:02,000\nBye\n")
    WriteSidecarJob.perform_now(again)
    assert_equal 3, SubtitleVersion.where(path:).count, "the original is only kept once"
  end

  test "versions must sit next to the video" do
    version = SubtitleVersion.new(media_file: @file, path: "#{@root}/elsewhere/Tiny (2020).en.srt", body: "x")
    assert_not version.valid?
    version.path = File.join(File.dirname(@video), "Tiny (2020).nfo")
    assert_not version.valid?
  end
end
