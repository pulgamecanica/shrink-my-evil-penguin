require "test_helper"

class ReplacementsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:member)
    now = Time.current
    @file = MediaFile.create!(path: "/data/movies/Big (2001)/Big (2001).mkv", library: "movie", size: 34_000_000_000, inode: 1, mtime: now,
                              scanned_at: now, duration: 7200, video_codec: "h264", height: 1080, audio: [ { "lang" => "eng", "codec" => "dts", "channels" => 6 } ])
    @modified = SecureRandom.hex(4)
  end

  teardown { FileUtils.rm_rf([ "#{Shrink::UPLOADS}/#{@token}", "#{Shrink::UPLOADS}/#{@token}.part" ]) if @token }

  def begin_upload(name: "big.mkv", size: 10)
    post uploads_replacements_path(media_file_id: @file.id, name:, size:, modified: @modified), as: :json
    response.parsed_body
  end

  def chunk(bytes, offset)
    patch upload_replacements_path(@token, media_file_id: @file.id, offset:), params: bytes, headers: { "CONTENT_TYPE" => "application/octet-stream" }
    response.parsed_body["size"]
  end

  test "upload in chunks, resume after a drop, then the check is queued" do
    @token = begin_upload["token"]
    assert_equal 4, chunk("abcd", 0)
    assert_equal 4, chunk("zz", 9), "a wrong offset answers with what the server has"
    assert_response :conflict
    assert_equal({ "token" => @token, "size" => 4 }, begin_upload.slice("token", "size"), "picking the same file again resumes")
    assert_equal 10, chunk("efghij", 4)

    assert_enqueued_with(job: AdvanceShrinkJob) do
      post replacements_path, params: { media_file_id: @file.id, token: @token, name: "big.mkv", size: 10 }
    end
    shrink = Shrink.last
    assert_redirected_to shrink
    assert_equal "#{Shrink::UPLOADS}/#{@token}/upload.mkv", shrink.replacement_path
    assert_equal "big.mkv", shrink.upload_name
    assert_equal "abcdefghij", File.read(shrink.replacement_path)

    post replacements_path, params: { media_file_id: @file.id, token: @token, name: "big.mkv", size: 10 }
    assert_redirected_to shrink, "one active shrink or replace per file"
  end

  test "non-video files, incomplete uploads and bad tokens are refused; another container is fine" do
    begin_upload(name: "notes.txt")
    assert_response :unprocessable_entity
    begin_upload(name: "big.mp4")
    assert_response :success
    @token = begin_upload["token"]
    chunk("abc", 0)
    post replacements_path, params: { media_file_id: @file.id, token: @token, name: "big.mkv", size: 10 }
    assert_redirected_to new_replacement_path(media_file_id: @file.id)
    assert_equal 0, Shrink.count
    patch upload_replacements_path("..", media_file_id: @file.id, offset: 0), params: "x"
    assert_response :not_found
  end

  test "the form, and old vs new once the worker has checked it" do
    get new_replacement_path(media_file_id: @file.id)
    assert_select "input[type=file][accept*='.mp4']"

    operation = Operation.create!(user: users(:member), media_file_ids: [ @file.id ], status: "confirmed")
    summary = { "video_codec" => "hevc", "height" => 1080, "duration" => 5000, "audio" => [], "subtitle_count" => 0 }
    shrink = operation.shrinks.create!(media_file: @file, replacement_path: "#{Shrink::UPLOADS}/x/big.small.mkv", status: "ready", stage: "return",
                                       snapshot: { "original" => summary.merge("size" => 34e9, "duration" => 7200), "replacement" => summary.merge("size" => 1.3e9) })
    get shrink_path(shrink)
    assert_select "h2", /big.small.mkv/
    assert_select "td", "hevc 1080p"
    assert_select "[role=alert]", /running times differ/
    assert_select "button", "Swap in"
  end
end
