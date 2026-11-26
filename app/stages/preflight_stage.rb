# Checks the source is still the file that was planned, takes the cross-machine lock, and checks space.
class PreflightStage < Stage
  def call
    current = stat(shrink.source_path) or raise Stale, "The file is gone (renamed or deleted since the scan)."
    inode, size, mtime = current
    file = shrink.media_file
    raise Stale, "The file changed since the scan (Radarr/Sonarr may have replaced it). Rescan and plan again." if inode != file.inode || size != file.size

    shrink.update!(snapshot: { "inode" => inode, "size" => size, "mtime" => mtime })
    lock!
    need = (size * 1.2).round + Config.get(:scratch_min_free_gb) * 1_000_000_000
    FileUtils.mkdir_p(shrink.work_dir)
    if free_bytes(shrink.work_dir) < need
      raise Failure, "Not enough scratch space: need #{(need / 1e9).round} GB free in #{Config.get(:scratch_dir)}."
    end
  end

  private
    # mkdir is atomic, also over NFS: the first machine to create the lock owns the file until it's done.
    def lock!
      FileUtils.mkdir_p(File.dirname(shrink.lock_dir)) rescue nil
      ok, _ = Probe.run("mkdir", shrink.lock_dir, timeout: 30)
      owner_file = File.join(shrink.lock_dir, "owner")
      if ok
        run!("sh", "-c", 'printf "%s\n" "$2" > "$1"', "sh", owner_file, shrink.lock_owner)
      else
        _, owner = Probe.run("cat", owner_file, timeout: 30)
        raise Failure, "Locked by #{owner.presence || 'another machine'}: it's already shrinking this file." unless owner.strip == shrink.lock_owner
      end
    end
end
