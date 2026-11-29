require "test_helper"

class ArrNamingTest < ActiveSupport::TestCase
  FakeArr = Struct.new(:naming, :parsed) do
    def parse(title) = { "parsedMovieInfo" => { "quality" => parsed.fetch(title) } }
  end

  def quality(name, version: 1, repack: false) = { "quality" => { "name" => name }, "revision" => { "version" => version, "real" => 0, "isRepack" => repack } }

  def client(format: "{Movie Title} ({Release Year}) {Quality Full}", rename: true, **parsed)
    FakeArr.new({ "renameMovies" => rename, "standardMovieFormat" => format }, parsed.transform_keys(&:to_s))
  end

  def renamed(client, current: "Dune (1984) Remux-1080p.mkv", upload: "Dune.1984.1080p.BRrip.x264.YIFY.mp4")
    ArrNaming.basename(client, movie: true, current:, upload:)
  end

  test "swaps only the quality part, keeping Radarr's title as it is" do
    arr = client("Dune (1984) Remux-1080p.mkv": quality("Remux-1080p"), "Dune.1984.1080p.BRrip.x264.YIFY.mp4": quality("Bluray-1080p"))
    assert_equal "Dune (1984) Bluray-1080p", renamed(arr)
  end

  test "Quality Full carries Proper / REPACK, both ways" do
    arr = client("Succession - S02E04 - Safe Room WEBDL-1080p Proper.mkv": quality("WEBDL-1080p", version: 2),
                 "Succession.S02E04.1080p.REPACK.mkv": quality("Bluray-1080p", repack: true))
    assert_equal "Succession - S02E04 - Safe Room Bluray-1080p REPACK",
                 renamed(arr, current: "Succession - S02E04 - Safe Room WEBDL-1080p Proper.mkv", upload: "Succession.S02E04.1080p.REPACK.mkv")
  end

  test "keeps the name when renaming is off there, the format has no quality, or the quality isn't in the name" do
    parsed = { "Dune (1984) Remux-1080p.mkv": quality("Remux-1080p"), "Dune.1984.1080p.BRrip.x264.YIFY.mp4": quality("Bluray-1080p") }
    assert_nil renamed(client(rename: false, **parsed))
    assert_nil renamed(client(format: "{Movie Title} ({Release Year})", **parsed))
    assert_nil renamed(client("Dune (1984).mkv": quality("Remux-1080p"), "Dune.1984.1080p.BRrip.x264.YIFY.mp4": quality("Bluray-1080p")), current: "Dune (1984).mkv")
  end
end
