class LibraryMatch
  SERVICES = %w[radarr sonarr qbittorrent seerr].freeze

  def initialize(files = MediaFile.all)
    @files = files.to_a
  end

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

    def qbittorrent(client)
      seeding = @files.select(&:seeding?)
      @files.each { _1.assign_attributes(torrent_hash: nil, torrent_name: nil) }
      return if seeding.empty?

      torrents = Torrents.listed(client)
      return if torrents.empty?

      _, out = Probe.run("find", *torrents.map { _1["content_path"] }.uniq, "-type", "f", "-printf", "%i\t%p\n", timeout: 300)
      torrent_path_by_inode = out.lines.grep(/\A\d+\t/).to_h { _1.chomp.split("\t", 2).then { |inode, path| [ inode.to_i, path ] } }
      seeding.each do |file|
        path = torrent_path_by_inode[file.inode] or next
        torrent = Torrents.holding(torrents, path) or next
        file.assign_attributes(torrent_hash: torrent["hash"], torrent_name: torrent["name"])
      end
    end

    def seerr(client)
      requests = client.requests
      by_key = requests.reverse.index_by { [ _1.dig("media", "mediaType"), _1.dig("media", "tmdbId") ] }
      @files.each do |file|
        type = file.library == "movie" ? "movie" : "tv"
        request = file.tmdb_id && by_key[[ type, file.tmdb_id ]]
        file.assign_attributes(requested_by: request&.dig("requestedBy", "displayName"),
                               requested_at: request&.dig("createdAt"))
      end
    end
end
