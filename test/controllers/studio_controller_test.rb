require "test_helper"

class StudioControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:member)
    now = Time.current
    @file = MediaFile.create!(path: "/data/movies/Big (2001)/Big (2001).mkv", library: "movie", size: 1, inode: 1, mtime: now, scanned_at: now,
                              duration: 60, probe: { "streams" => [ { "index" => 2, "codec_type" => "subtitle", "codec_name" => "subrip", "tags" => { "language" => "spa" } },
                                                                    { "index" => 3, "codec_type" => "subtitle", "codec_name" => "hdmv_pgs_subtitle" } ] })
  end

  teardown { FileUtils.rm_rf(Studio.dir(@file)) }

  test "the page queues reading the file and works without Jellyfin" do
    assert_enqueued_with(job: StudioPrepareJob) { get studio_path(@file) }
    assert_response :success
    assert_select "[role=alert]", /in Jellyfin \(yet\)/
  end

  test "status lists the embedded tracks while the file is being read" do
    get studio_status_path(@file)
    tracks = response.parsed_body["tracks"]
    assert_equal [ [ "e2", "Spanish", true ], [ "e3", "Unknown", false ] ], tracks.map { _1.values_at("key", "language", "text") }
  end

  test "saving an embedded track creates a new sidecar and queues the write" do
    assert_enqueued_with(job: WriteSidecarJob) do
      post studio_versions_path(@file), params: { body: "1\n00:00:01,000 --> 00:00:02,000\nHola", lang: "spa", forced: "0" }, as: :json
    end
    assert_response :created
    assert_equal "/data/movies/Big (2001)/Big (2001).es.srt", response.parsed_body["path"]
    assert SubtitleVersion.last.body.end_with?("\n")

    post studio_versions_path(@file), params: { body: "x", lang: "spa" }, as: :json
    assert_equal "/data/movies/Big (2001)/Big (2001).es.2.srt", response.parsed_body["path"], "a name already used gets a number"
  end

  test "a save can't write outside the video's folder" do
    post studio_versions_path(@file), params: { body: "x", path: "/data/movies/Other/Other.en.srt" }, as: :json
    assert_response :unprocessable_content
    post studio_versions_path(@file), params: { body: "x", path: "/data/movies/Big (2001)/Big (2001).mkv" }, as: :json
    assert_response :unprocessable_content
  end

  test "versions of another folder aren't listed or served" do
    other = SubtitleVersion.insert!({ path: "/data/movies/Other/Other.en.srt", body: "secret", status: "written", created_at: Time.current, updated_at: Time.current })
    get studio_versions_path(@file, path: "/data/movies/Other/Other.en.srt")
    assert_response :bad_request
    get studio_version_path(@file, version_id: other.rows.first.first)
    assert_response :not_found
  end

  test "a stuck video stream is tried once and never takes more than its share of web threads" do
    @file.update!(jellyfin_id: "abc")
    Integration.for(:jellyfin).update!(url: "http://jellyfin.test", enabled: true, credentials: { "api_key" => "k" })
    stream = stub_request(:get, "http://jellyfin.test/Videos/abc/hls1/main/0.ts").to_timeout
    3.times { get studio_hls_path(@file, rest: "hls1/main/0.ts") }
    assert_response :bad_gateway
    assert_requested stream, times: 3

    StudioController::VIDEO_SLOTS.acquire(2)
    get studio_hls_path(@file, rest: "hls1/main/0.ts")
    assert_response :service_unavailable
    assert_requested stream, times: 3
  ensure
    StudioController::VIDEO_SLOTS.release(2 - StudioController::VIDEO_SLOTS.available_permits)
  end

  test "the docs render from docs/*.md with a sidebar of sections, alone or embedded" do
    get docs_path("subtitle-studio")
    assert_select "h2#saving-and-versions"
    assert_select "nav[aria-label=Contents] a[href='#saving-and-versions']", "Saving and versions"
    get docs_path("subtitle-studio", embed: 1)
    assert_select "nav[aria-label=Contents]"
    assert_no_match "navbar", response.body, "embedded docs come without the app layout"
    get docs_path("../Gemfile")
    assert_response :not_found
  end

  test "the Studio home searches by name and groups episodes by series" do
    now = Time.current
    ep = ->(n) { MediaFile.create!(path: "/data/shows/Show (2020)/Season 1/Show - S01E0#{n}.mkv", library: "show", size: 1, inode: 10 + n, mtime: now, scanned_at: now) }
    ep.(1)
    ep.(2)
    get subtitles_path(q: "show - s01")
    assert_select "details summary", /Show \(2020\)/
    assert_select "details li a", 2
    get subtitles_path(q: "100%")
    assert_select "h2", /0 files matching/
  end

  test "titles opened or saved in the Studio are listed as projects, newest first" do
    get subtitles_path
    assert_select "p", "No projects yet"
    SubtitleVersion.create!(media_file: @file, path: "/data/movies/Big (2001)/Big (2001).en.srt", body: "x", status: "written")
    get subtitles_path
    assert_select "a[href='#{studio_path(@file)}']", minimum: 2
    assert_match "1 save", response.body
  end
end
