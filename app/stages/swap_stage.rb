class SwapStage < Stage
  def call
    current = stat(shrink.old_path)
    result = stat(shrink.tmp_path)
    placed = shrink.renames? ? stat(shrink.target_path) : current
    if result.nil? && placed && placed[1] == shrink.output_bytes && placed[0] != shrink.snapshot["inode"]
      remove_old(current)
      return shrink.event!("Already swapped.")
    end
    raise Failure, "The verified result is missing; the library file was not changed." if result.nil?
    raise Stale, "The library file changed just before the swap; nothing was changed." if current != snapshot_stat
    raise Failure, "#{shrink.target_path} appeared in the library; nothing was changed." if shrink.renames? && placed

    run!("mv", "-f", shrink.tmp_path, shrink.target_path)
    remove_old(current)
    inode, size, mtime = stat(shrink.target_path)
    shrink.update!(snapshot: shrink.snapshot.merge("new_inode" => inode, "new_size" => size, "new_mtime" => mtime))
    shrink.event!("Swapped: the library file is now #{(size / 1e9).round(2)} GB#{" (renamed to #{File.basename(shrink.target_path)})" if shrink.renames?}.")
  end

  private
    def snapshot_stat = shrink.snapshot.values_at("inode", "size", "mtime")

    def remove_old(current)
      return unless shrink.renames?

      run!("rm", "-f", shrink.old_path) if current == snapshot_stat
      move_sidecars
      file = shrink.media_file
      MediaFile.where(path: shrink.target_path).where.not(id: file.id).delete_all
      file.update!(path: shrink.target_path, container: shrink.target_ext.downcase) unless file.path == shrink.target_path
    end

    SIDECARS = %w[srt ass ssa vtt sub idx sup].freeze

    def move_sidecars
      old_base = File.basename(shrink.old_path, ".*")
      new_base = File.basename(shrink.target_path, ".*")
      return if old_base == new_base

      dir = File.dirname(shrink.target_path)
      _, out = Probe.run("find", dir, "-maxdepth", "1", "-type", "f", timeout: 60)
      moved = out.lines.map(&:chomp).select do |path|
        name = File.basename(path)
        name.start_with?("#{old_base}.") && SIDECARS.include?(File.extname(name).delete(".").downcase)
      end.filter_map do |path|
        dest = File.join(dir, new_base + File.basename(path).delete_prefix(old_base))
        next if stat(dest)
        run!("mv", path, dest) && File.basename(dest)
      end
      shrink.event!("Renamed #{moved.size} subtitle file(s) to match: #{moved.join(', ')}.") if moved.any?
    end
end
