require "test_helper"

class BrowseControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:member)
    now = Time.current
    { "/data/movies/Big (2001)/Big (2001).mkv" => 50, "/data/movies/Small (2002)/Small (2002).mkv" => 5 }.each_with_index do |(path, gb), i|
      MediaFile.create!(path:, library: "movie", size: gb * 1_000_000_000, inode: i + 1, nlink: 2 - i, mtime: now, scanned_at: now,
                        video_codec: "h264", height: 1080, audio: [ { "lang" => "eng" }, { "lang" => "rus" } ])
    end
  end

  test "library roots, then folders sorted by size" do
    get root_path
    assert_response :success
    assert_select "td", text: /Movies · \/data\/movies/

    get browse_path(path: "/data/movies")
    names = css_select("tbody td:nth-child(2) a").map { _1.text.strip }
    assert_equal [ "📁 Big (2001)", "📁 Small (2002)" ], names

    get browse_path(path: "/data/movies/Big (2001)")
    assert_select "span.badge", text: "rus" # amber: not in the default preset
  end

  test "paths outside the libraries are refused" do
    get browse_path(path: "/etc")
    assert_redirected_to root_path
  end

  test "rescan queues a forced scan" do
    assert_enqueued_with(job: ScanLibraryJob, args: [ { force: true } ]) { post rescan_browse_path }
  end
end
