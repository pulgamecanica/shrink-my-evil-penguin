class PreflightStage < Stage
  def call
    current = stat(shrink.source_path) or raise Stale, "The file is gone (renamed or deleted since the scan)."
    inode, size, mtime = current
    file = shrink.media_file
    raise Stale, "The file changed since the scan (Radarr/Sonarr may have replaced it). Rescan and plan again." if inode != file.inode || size != file.size

    shrink.update!(snapshot: { "inode" => inode, "size" => size, "mtime" => mtime, "path" => shrink.source_path })
    lock!
    return check_upload if shrink.replace?

    need = (size * 1.2).round + Config.get(:scratch_min_free_gb) * 1_000_000_000
    FileUtils.mkdir_p(shrink.work_dir)
    if free_bytes(shrink.work_dir) < need
      raise Failure, "Not enough scratch space: need #{(need / 1e9).round} GB free in #{Config.get(:scratch_dir)}."
    end
  end

  private
    def check_upload
      raise Failure, "The uploaded file is gone (#{shrink.replacement_path}); upload it again." unless File.exist?(shrink.replacement_path)
      raise Failure, "#{shrink.target_path} already exists in the library; remove one of the two first." if shrink.renames? && stat(shrink.target_path)
    end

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
