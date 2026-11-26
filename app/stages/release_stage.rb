# Deletes the torrent and its files. After the swap they are the only name left for the old inode,
# so this is what actually frees the space.
class ReleaseStage < Stage
  def call
    file = shrink.media_file
    integration = Integration.for(:qbittorrent)
    if file.torrent_hash.nil?
      message = file.seeding? ? "No torrent was found for this file: its space comes back once the other hardlinked copy is removed." : "No torrent: the space is free already."
      return shrink.event!(message, level: file.seeding? ? "warn" : "info")
    end
    return shrink.event!("qBittorrent isn't configured: the torrent #{file.torrent_name} was left alone.", level: "warn") unless integration.active?

    client = integration.client
    torrent = client.torrent(file.torrent_hash)
    return shrink.event!("The torrent is already gone from qBittorrent.") if torrent.nil?

    path = torrent["content_path"].to_s
    libraries = Config.get(:movie_libraries) + Config.get(:show_libraries)
    if libraries.any? { path == _1 || path.start_with?("#{_1.chomp('/')}/") || _1.start_with?("#{path.chomp('/')}/") }
      raise Failure, "Refusing to delete torrent #{torrent['name']}: its files are inside the library (#{path})."
    end

    client.delete_with_files(file.torrent_hash)
    MediaFile.where(torrent_hash: file.torrent_hash).update_all(torrent_hash: nil, torrent_name: nil) # season-pack siblings
    shrink.event!("Deleted torrent #{torrent['name']} and its files.")
  end
end
