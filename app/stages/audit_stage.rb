# Checks the end state everywhere and records what (if anything) is left over. Never changes anything.
class AuditStage < Stage
  def call
    issues = []
    file = shrink.media_file
    inode, size, mtime = stat(shrink.source_path)
    issues << "the library file has the wrong size" if size != shrink.output_bytes
    issues << "the library file is still the old one" if inode == shrink.snapshot["inode"]
    _, links = Probe.run("stat", "-c", "%h", shrink.source_path, timeout: 30)
    issues << "the library file still has #{links.strip} hardlinks" if links.to_i > 1

    issues.concat(arr_issues(file))
    if file.torrent_hash && Integration.for(:qbittorrent).active? && Integration.for(:qbittorrent).client.torrent(file.torrent_hash)
      issues << "the torrent is still in qBittorrent"
    end

    refresh_media_file(file, inode, size, mtime)
    release_lock
    if issues.empty?
      shrink.event!("Audit: sound ✓")
    else
      shrink.update!(error: "Audit: #{issues.join('; ')}.")
      shrink.event!("Audit found: #{issues.join('; ')}.", level: "warn")
    end
  end

  private
    def arr_issues(file)
      return [] if file.arr_id.nil?
      integration = Integration.for(shrink.movie? ? :radarr : :sonarr)
      return [] unless integration.active?

      if shrink.movie?
        integration.client.movie(file.arr_id)
        [ "the movie is still in Radarr" ]
      else
        file.episode_ids.any? { integration.client.episode(_1)["monitored"] } ? [ "an episode is still monitored in Sonarr" ] : []
      end
    rescue ApiClient::Error => e
      e.not_found? ? [] : [ "couldn't ask #{integration.name} (#{e.message})" ]
    end

    # Keeps the Library page right without waiting for the next scan.
    def refresh_media_file(file, inode, size, mtime)
      ok, json = Probe.run("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", shrink.source_path,
                           timeout: 120, stderr: false)
      file.apply_probe(JSON.parse(json)) if ok
      file.assign_attributes(inode:, size:, mtime: Time.at(mtime), nlink: 1, torrent_hash: nil, torrent_name: nil, scanned_at: Time.current)
      shrink.movie? ? file.assign_attributes(arr_id: nil, monitored: nil) : file.assign_attributes(monitored: false)
      file.save!
    end

    def release_lock = Probe.run("rm", "-rf", shrink.lock_dir, timeout: 30)
end
