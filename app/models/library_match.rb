# Links media files to Radarr/Sonarr, their torrent in qBittorrent and their Seerr request (SPEC §10).
# A few bulk API calls per service, never one per file. Runs after every scan over the whole library,
# and again in preflight for the selected files, so anything the scan missed is retried before a shrink.
# A service that is off or failing is skipped; the error goes into the returned hash, never raised.
class LibraryMatch
  SERVICES = %w[radarr sonarr qbittorrent seerr].freeze

  def initialize(files = MediaFile.all)
    @files = files.to_a
  end

  # → { "radarr" => "ok" | "skipped" | error message, ... }
  def run
    SERVICES.to_h do |kind|
      integration = Integration.for(kind)
      next [ kind, "skipped" ] unless integration.active?

      send(kind, integration.client)
      [ kind, "ok" ]
    rescue ApiClient::Error, Probe::Timeout => e
      [ kind, e.message ]
    end.tap { @files.each { |f| f.matched_at = Time.current; f.save! if f.changed? } }
  end

  private
    def movies = @files.select { _1.library == "movie" }
    def shows = @files.select { _1.library == "show" }

    def radarr(client)
      by_path = client.movies.select { _1["hasFile"] }.index_by { _1.dig("movieFile", "path") }
      movies.each do |file|
        movie = by_path[file.path]
        file.assign_attributes(arr_id: movie&.dig("id"), monitored: movie&.dig("monitored"), tmdb_id: movie&.dig("tmdbId"),
                               original_lang: Language.from_name(movie&.dig("originalLanguage", "name")))
      end
    end

    def sonarr(client)
      wanted = shows.index_by(&:path)
      return if wanted.empty?

      client.series.each do |series|
        next unless wanted.keys.any? { _1.start_with?("#{series['path']}/") }

        episodes = client.episodes(series["id"]).group_by { _1["episodeFileId"] }
        client.episode_files(series["id"]).each do |episode_file|
          file = wanted[episode_file["path"]] or next
          eps = episodes.fetch(episode_file["id"], [])
          file.assign_attributes(arr_id: series["id"], tvdb_id: series["tvdbId"], tmdb_id: series["tmdbId"],
                                 episode_ids: eps.map { _1["id"] }, monitored: eps.any? { _1["monitored"] },
                                 original_lang: Language.from_name(series.dig("originalLanguage", "name")))
        end
      end
    end

    # Matched by inode: a library file and the torrent's copy are the same inode when hardlinked.
    def qbittorrent(client)
      seeding = @files.select(&:seeding?)
      @files.each { _1.assign_attributes(torrent_hash: nil, torrent_name: nil) }
      return if seeding.empty?

      categories = Config.get(:torrent_categories)
      torrents = client.torrents.select { categories.empty? || categories.include?(_1["category"]) }
      return if torrents.empty?

      # Only the video torrents' own files are listed (a music collection would take minutes over NFS).
      # find skips paths that no longer exist, so its exit status is ignored.
      _, out = Probe.run("find", *torrents.map { _1["content_path"] }.uniq, "-type", "f", "-printf", "%i\t%p\n", timeout: 300)
      torrent_path_by_inode = out.lines.grep(/\A\d+\t/).to_h { _1.chomp.split("\t", 2).then { |inode, path| [ inode.to_i, path ] } }
      seeding.each do |file|
        path = torrent_path_by_inode[file.inode] or next
        torrent = torrents.find { |t| path == t["content_path"] || path.start_with?("#{t['content_path']}/") } or next
        file.assign_attributes(torrent_hash: torrent["hash"], torrent_name: torrent["name"])
      end
    end

    def seerr(client)
      requests = client.requests
      by_key = requests.reverse.index_by { [ _1.dig("media", "mediaType"), _1.dig("media", "tmdbId") ] } # newest wins
      @files.each do |file|
        type = file.library == "movie" ? "movie" : "tv"
        request = file.tmdb_id && by_key[[ type, file.tmdb_id ]]
        file.assign_attributes(requested_by: request&.dig("requestedBy", "displayName"),
                               requested_at: request&.dig("createdAt"))
      end
    end
end
