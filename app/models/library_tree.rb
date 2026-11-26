# ncdu-style view of media_files: the children of a folder, with sizes summed over everything beneath.
class LibraryTree
  Node = Data.define(:name, :path, :size, :count, :seeding, :tracked, :torrents, :requesters, :file, :sample, :entries) do
    def folder? = file.nil?
    def info = file || sample # a movie folder holding one file shows that file's details
  end

  def self.roots
    libs = Config.get(:movie_libraries).map { [ _1, "Movies" ] } + Config.get(:show_libraries).map { [ _1, "Shows" ] }
    libs.map { |dir, label| folder("#{label} · #{dir}", dir, MediaFile.under(dir).to_a) }.sort_by { -_1.size }
  end

  def self.children(dir)
    prefix = "#{dir.chomp('/')}/"
    MediaFile.under(dir).to_a.group_by { _1.path.delete_prefix(prefix).split("/", 2).first }.map do |name, files|
      only = files.one? && files.first.path == prefix + name
      only ? leaf(files.first) : folder(name, prefix + name, files)
    end.sort_by { -_1.size }
  end

  def self.library_root(path)
    (Config.get(:movie_libraries) + Config.get(:show_libraries)).find { path == _1 || path.start_with?("#{_1.chomp('/')}/") }
  end

  def self.folder(name, path, files)
    Node.new(name:, path:, file: nil, sample: (files.first if files.one?), **totals(files))
  end

  def self.leaf(file)
    Node.new(name: file.name, path: file.path, file:, sample: nil, **totals([ file ]))
  end

  def self.totals(files)
    { size: files.sum(&:size), count: files.size, seeding: files.count(&:seeding?), tracked: files.count(&:arr_id),
      torrents: files.count(&:torrent_hash), requesters: files.filter_map(&:requested_by).uniq,
      entries: files.map { [ _1.id, _1.size ] } }
  end
end
