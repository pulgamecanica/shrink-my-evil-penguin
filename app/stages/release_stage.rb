class ReleaseStage < Stage
  def call
    file = shrink.media_file
    old_inode = shrink.snapshot["inode"]
    integration = Integration.for(:qbittorrent)
    unless integration.active?
      message = file.torrent_hash ? "qBittorrent isn't configured: the torrent #{file.torrent_name} was left alone." : "No torrent: the space is free already."
      return shrink.event!(message, level: file.torrent_hash ? "warn" : "info")
    end

    client = integration.client
    if (released = shrink.snapshot["released_torrent"]) && client.torrent(released).nil?
      return shrink.event!("The torrent is already deleted.")
    end
    torrent = linked_torrent(client, file, old_inode)
    torrent ||= Torrents.by_inode(client, old_inode) if file.torrent_hash || file.seeding?
    return no_torrent(file) unless torrent

    path = torrent["content_path"].to_s
    libraries = Config.get(:movie_libraries) + Config.get(:show_libraries)
    if libraries.any? { path == _1 || path.start_with?("#{_1.chomp('/')}/") || _1.start_with?("#{path.chomp('/')}/") }
      raise Failure, "Refusing to delete torrent #{torrent['name']}: its files are inside the library (#{path})."
    end

    client.delete_with_files(torrent["hash"])
    shrink.update!(snapshot: shrink.snapshot.merge("released_torrent" => torrent["hash"]))
    MediaFile.where(torrent_hash: [ torrent["hash"], file.torrent_hash ].compact.uniq).update_all(torrent_hash: nil, torrent_name: nil)
    shrink.event!("Deleted torrent #{torrent['name']} and its files.")
  end

  private
    def linked_torrent(client, file, old_inode)
      return nil unless file.torrent_hash

      torrent = client.torrent(file.torrent_hash)
      return torrent if torrent && torrent["content_path"].present? && Torrents.holds_inode?(torrent, old_inode)

      shrink.event!("The linked torrent #{file.torrent_name} doesn't hold this file#{' (it has no files)' if torrent && torrent['content_path'].blank?}; looking for the one that does.", level: "warn")
      nil
    end

    def no_torrent(file)
      if file.seeding?
        shrink.event!("No torrent holds the old file: its space comes back once its other copy is removed.", level: "warn")
      else
        shrink.event!("No torrent: the space is free already.")
      end
    end
end
