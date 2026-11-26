require "test_helper"

class LibraryMatchTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir("smep-match")
    Config.set(:torrent_root, "#{@root}/torrents")
    @movie_path = "#{@root}/movies/Nausicaa (1984)/Nausicaa (1984).mkv"
    FileUtils.mkdir_p([ File.dirname(@movie_path), "#{@root}/torrents/radarr/Nausicaa.1984", "#{@root}/torrents/lidarr/Album" ])
    File.write(@movie_path, "x")
    File.link(@movie_path, "#{@root}/torrents/radarr/Nausicaa.1984/nausicaa.mkv")
    now = Time.current
    @movie = MediaFile.create!(path: @movie_path, library: "movie", size: 1, inode: File.stat(@movie_path).ino, nlink: 2, mtime: now, scanned_at: now)
    @episode = MediaFile.create!(path: "/data/shows/Show/Season 01/Show S01E01.mkv", library: "show", size: 1, inode: 999_999, mtime: now, scanned_at: now)

    { radarr: "http://radarr", sonarr: "http://sonarr", seerr: "http://seerr" }.each do |kind, url|
      Integration.for(kind).update!(url:, credentials: { "api_key" => "k" })
    end
    Integration.for(:qbittorrent).update!(url: "http://qbit", credentials: {})
  end

  teardown { FileUtils.rm_rf(@root) }

  test "links files to Radarr, Sonarr, the torrent (by inode) and the Seerr request" do
    stub_request(:get, "http://radarr/api/v3/movie").to_return(body: [
      { id: 7, tmdbId: 81, monitored: true, hasFile: true, originalLanguage: { name: "Japanese" }, movieFile: { path: @movie_path } }
    ].to_json)
    stub_request(:get, "http://sonarr/api/v3/series").to_return(body: [
      { id: 3, tvdbId: 30, tmdbId: 31, path: "/data/shows/Show", originalLanguage: { name: "Korean" } }
    ].to_json)
    stub_request(:get, "http://sonarr/api/v3/episode?seriesId=3").to_return(body: [ { id: 11, episodeFileId: 5, monitored: true } ].to_json)
    stub_request(:get, "http://sonarr/api/v3/episodefile?seriesId=3").to_return(body: [ { id: 5, path: @episode.path } ].to_json)
    stub_request(:get, "http://qbit/api/v2/torrents/info").to_return(body: [
      { hash: "abc", name: "Nausicaa.1984", category: "radarr", content_path: "#{@root}/torrents/radarr/Nausicaa.1984" },
      { hash: "zzz", name: "Album", category: "lidarr", content_path: "#{@root}/torrents/lidarr/Album" }
    ].to_json)
    stub_request(:get, %r{http://seerr/api/v1/request}).to_return(
      { body: { results: [ { media: { mediaType: "movie", tmdbId: 81 }, requestedBy: { displayName: "mom" }, createdAt: "2026-01-01T00:00:00Z" } ] }.to_json },
      { body: { results: [] }.to_json })

    result = LibraryMatch.new.run
    assert_equal %w[ok], result.values.uniq

    @movie.reload
    assert_equal [ 7, 81, "jpn", "abc", "mom" ], [ @movie.arr_id, @movie.tmdb_id, @movie.original_lang, @movie.torrent_hash, @movie.requested_by ]
    @episode.reload
    assert_equal [ 3, [ 11 ], "kor", true ], [ @episode.arr_id, @episode.episode_ids, @episode.original_lang, @episode.monitored ]
  end

  test "a failing service is reported, the others still match" do
    stub_request(:get, "http://radarr/api/v3/movie").to_return(status: 401)
    stub_request(:get, "http://sonarr/api/v3/series").to_return(body: "[]")
    stub_request(:get, "http://qbit/api/v2/torrents/info").to_return(body: "[]")
    stub_request(:get, %r{http://seerr/api/v1/request}).to_return(body: { results: [] }.to_json)

    result = LibraryMatch.new.run
    assert_match "rejected", result["radarr"]
    assert_equal "ok", result["sonarr"]
    assert @movie.reload.matched_at
  end
end
