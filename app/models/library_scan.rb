# Walks the libraries and keeps media_files in sync (SPEC §10). Only files whose inode, size or mtime
# changed are probed again, so a rescan is cheap. Progress lives in Setting[:scan] for the Browse page.
class LibraryScan
  FIND_FORMAT = "%i\t%n\t%s\t%T@\t%p\n"
  PROBE_THREADS = 6 # ffprobe mostly waits on the network

  def run
    started = Time.current
    roots = Config.get(:movie_libraries).map { [ _1, "movie" ] } + Config.get(:show_libraries).map { [ _1, "show" ] }
    found = roots.flat_map { |root, library| list(root).map { _1.merge(library:) } }
    existing = MediaFile.where(path: found.map { _1[:path] }).index_by(&:path)

    files = found.map { |entry| prepare(existing[entry[:path]] || MediaFile.new(path: entry[:path]), entry) }
    to_probe = Queue.new.tap { |q| files.select { _1[1] }.each { q << _1[0] } }.tap(&:close)
    done = files.size - to_probe.size
    lock = Mutex.new
    workers = Array.new(PROBE_THREADS) do
      Thread.new do
        while (file = to_probe.pop)
          probe(file)
          lock.synchronize { done += 1 }
        end
      end
    end
    progress!(done:, total: files.size, started:) until workers.all? { _1.join(2) }
    files.each { _1[0].save! }
    MediaFile.where.not(path: found.map { _1[:path] }).where(library: roots.map(&:last).uniq).delete_all
    MediaFile.where.not(library: roots.map(&:last)).delete_all
    progress!(state: "idle", done: found.size, total: found.size, started:, finished: Time.current)
  rescue Probe::Timeout => e
    progress!(state: "idle", error: e.message, started:, finished: Time.current)
    raise
  end

  private
    def list(root)
      ok, out = Probe.run("find", root, "-type", "f", "-printf", FIND_FORMAT, timeout: 120)
      raise Probe::Timeout, "Can't list #{root}: #{out}" unless ok || out.present?

      out.lines.filter_map do |line|
        inode, nlink, size, mtime, path = line.chomp.split("\t", 5)
        next unless path && MediaFile::EXTENSIONS.include?(File.extname(path).delete(".").downcase)
        { path:, inode: inode.to_i, nlink: nlink.to_i, size: size.to_i, mtime: Time.at(mtime.to_f) }
      end
    end

    # → [file, needs_probe]
    def prepare(file, entry)
      changed = file.new_record? || [ file.inode, file.size, file.mtime.to_f.round ] != [ entry[:inode], entry[:size], entry[:mtime].to_f.round ]
      file.assign_attributes(entry.merge(container: File.extname(entry[:path]).delete(".").downcase, scanned_at: Time.current))
      [ file, changed || file.probe.nil? ]
    end

    def probe(file)
      ok, out = Probe.run("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", file.path, timeout: 60, stderr: false)
      ok ? file.apply_probe(JSON.parse(out)) : (file.probe_error = out.lines.last.to_s.strip.presence || "ffprobe failed")
    rescue JSON::ParserError
      file.probe_error = "ffprobe returned invalid JSON"
    end

    def progress!(started:, state: "running", **data)
      Setting[:scan] = { "state" => state, "started_at" => started.iso8601 }.merge(data.transform_keys(&:to_s).transform_values { _1.is_a?(Time) ? _1.iso8601 : _1 })
      Turbo::StreamsChannel.broadcast_refresh_to(:library)
    end
end
