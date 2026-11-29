module Torrents
  module_function

  # A torrent without metadata has an empty content_path, which every path would "start with".
  def listed(client)
    categories = Config.get(:torrent_categories)
    client.torrents.select { (categories.empty? || categories.include?(_1["category"])) && _1["content_path"].present? }
  end

  def holding(torrents, path)
    torrents.select { |t| path == t["content_path"] || path.start_with?("#{t['content_path'].chomp('/')}/") }
            .max_by { _1["content_path"].size }
  end

  def holds_inode?(torrent, inode)
    ok, out = Probe.run("find", torrent["content_path"], "-inum", inode.to_s, "-print", "-quit", timeout: 120)
    ok && out.present?
  end

  def by_inode(client, inode)
    torrents = listed(client)
    return nil if torrents.empty?

    _, out = Probe.run("find", *torrents.map { _1["content_path"] }.uniq, "-inum", inode.to_s, "-print", "-quit", timeout: 300)
    out.lines.first&.chomp.presence&.then { holding(torrents, _1) }
  end
end
