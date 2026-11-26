# Last look before the point of no return: the library file is exactly what was shrunk,
# the verified result is still there, and this machine still holds the lock.
class RecheckStage < Stage
  def call
    current = stat(shrink.source_path) or raise Stale, "The library file is gone; nothing was changed."
    expected = shrink.snapshot.values_at("inode", "size", "mtime")
    raise Stale, "The library file changed since it was shrunk (Radarr/Sonarr upgrade?); nothing was changed." if current != expected

    _, size, _ = stat(shrink.tmp_path)
    raise Failure, "The verified result is missing from #{shrink.tmp_path}." if size != shrink.output_bytes

    _, owner = Probe.run("cat", File.join(shrink.lock_dir, "owner"), timeout: 30)
    raise Failure, "This machine no longer holds the lock (#{owner.presence || 'none'})." unless owner.strip == shrink.lock_owner
  end
end
