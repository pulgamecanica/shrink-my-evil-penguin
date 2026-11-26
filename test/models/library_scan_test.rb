require "test_helper"

class LibraryScanTest < ActiveSupport::TestCase
  setup do
    skip "ffmpeg not installed" unless system("ffmpeg -version", out: File::NULL, err: File::NULL)
    @root = Dir.mktmpdir("smep-lib")
    Config.set(:movie_libraries, File.join(@root, "movies"))
    Config.set(:show_libraries, File.join(@root, "shows"))
    @movie = File.join(@root, "movies/Tiny (2020)/Tiny (2020).mkv")
    FileUtils.mkdir_p([ File.dirname(@movie), File.join(@root, "shows/Show/Season 01"), File.join(@root, "torrents") ])
    system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:duration=1", "-f", "lavfi", "-i", "sine=duration=1",
           "-f", "lavfi", "-i", "sine=duration=1", "-map", "0", "-map", "1", "-map", "2", "-c:v", "mpeg4", "-c:a", "aac",
           "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=ger", @movie, exception: true)
    FileUtils.cp(@movie, File.join(@root, "shows/Show/Season 01/Show S01E01.mkv"))
    File.write(File.join(@root, "movies/Tiny (2020)/poster.jpg"), "not a video")
    File.link(@movie, File.join(@root, "torrents/tiny.mkv"))
  end

  teardown { FileUtils.rm_rf(@root) if @root }

  test "scans, probes, detects seeding, and forgets deleted files" do
    LibraryScan.new.run
    movie = MediaFile.find_by!(path: @movie)
    assert_equal "movie", movie.library
    assert_equal "mpeg4", movie.video_codec
    assert_equal 240, movie.height
    assert_equal %w[eng deu], movie.audio_langs
    assert movie.seeding?
    assert_equal 2, MediaFile.count # the poster is ignored
    assert_equal "idle", Setting[:scan]["state"]

    tree = LibraryTree.children(File.join(@root, "movies"))
    assert_equal [ "Tiny (2020)" ], tree.map(&:name)
    assert_equal 1, tree.first.seeding

    File.unlink(File.join(@root, "torrents/tiny.mkv"))
    FileUtils.rm_rf(File.join(@root, "shows/Show"))
    LibraryScan.new.run
    assert_not MediaFile.find_by!(path: @movie).seeding?
    assert_equal 1, MediaFile.count
  end
end
