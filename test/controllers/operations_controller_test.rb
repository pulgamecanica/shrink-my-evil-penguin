require "test_helper"

class OperationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:member)
    now = Time.current
    probe = { "streams" => [ { "index" => 0, "codec_type" => "video", "codec_name" => "h264", "height" => 1080, "tags" => { "NUMBER_OF_BYTES" => "30000000000" } },
                             { "index" => 1, "codec_type" => "audio", "codec_name" => "dts", "channels" => 6, "tags" => { "language" => "rus", "NUMBER_OF_BYTES" => "2000000000" } },
                             { "index" => 2, "codec_type" => "audio", "codec_name" => "dts", "channels" => 6, "tags" => { "language" => "eng", "NUMBER_OF_BYTES" => "2000000000" } } ] }
    @file = MediaFile.create!(path: "/data/movies/Big (2001)/Big (2001).mkv", library: "movie", size: 34_000_000_000, inode: 1, mtime: now,
                              scanned_at: now, duration: 7200, probe:, container: "mkv", torrent_hash: "abc", torrent_name: "Big.2001", nlink: 2)
    @sibling = MediaFile.create!(path: "/data/movies/Big (2001)/Extra.mkv", library: "movie", size: 1, inode: 2, mtime: now, scanned_at: now, torrent_hash: "abc")
  end

  test "plan a selection: preflight report, re-check queued, preset switch and per-run override" do
    assert_enqueued_with(job: MatchOperationJob) do
      post operations_path, params: { media_file_ids: @file.id.to_s }
    end
    operation = Operation.last
    assert_redirected_to operation
    assert_equal presets(:balanced), operation.preset

    follow_redirect!
    assert_response :success
    assert_select "td", text: "rus"
    assert_match "Season pack", response.body

    patch operation_path(operation), params: { settings: { keep_langs: "eng, rus" } }
    assert_equal %w[eng rus], operation.reload.resolved.keep_langs
    assert_equal [ :keep_langs ], operation.overridden_fields

    patch operation_path(operation), params: { operation: { preset_id: presets(:quick).id } }
    assert_equal "tracks-only", operation.reload.resolved.profile
    assert_empty operation.overridden_fields
  end

  test "an empty selection goes back to the library" do
    post operations_path, params: { media_file_ids: "" }
    assert_redirected_to root_path
  end
end
