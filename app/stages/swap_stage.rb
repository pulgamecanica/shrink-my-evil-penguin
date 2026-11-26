# Replaces the library file with the verified result: one rename on the same filesystem, so Jellyfin
# and the *arrs see either the old file or the new one, never half of either. Same path, same name.
class SwapStage < Stage
  def call
    current = stat(shrink.source_path)
    result = stat(shrink.tmp_path)
    if result.nil? && current && current[1] == shrink.output_bytes && current[0] != shrink.snapshot["inode"]
      return shrink.event!("Already swapped.") # a retry after the rename went through
    end
    raise Failure, "The verified result is missing; the library file was not changed." if result.nil?
    raise Stale, "The library file changed just before the swap; nothing was changed." if current != shrink.snapshot.values_at("inode", "size", "mtime")

    run!("mv", "-f", shrink.tmp_path, shrink.source_path)
    inode, size, mtime = stat(shrink.source_path)
    shrink.update!(snapshot: shrink.snapshot.merge("new_inode" => inode, "new_size" => size, "new_mtime" => mtime))
    shrink.event!("Swapped: the library file is now #{(size / 1e9).round(2)} GB.")
  end
end
